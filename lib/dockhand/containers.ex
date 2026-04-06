defmodule Dockhand.Containers do
  @moduledoc """
  Internal container lifecycle helpers used by `Dockhand`.

  This module adds higher-level behavior on top of the raw Docker API wrappers,
  such as pulling missing images, waiting for containers to stop, and polling
  health checks.
  """

  require Logger

  @stop_container_timeout 30

  @doc """
  Creates a container without starting it.
  """
  def create(container_config, name \\ nil) do
    api().create_container(container_config, name)
  end

  @doc """
  Creates and starts a container.

  If the create request fails with a Docker `404`, the image is pulled and the
  create request is retried once.
  """
  def run(container_config, name \\ nil) do
    with {:ok, container_id} <- create_or_pull(container_config, name),
         :ok <- start(container_id) do
      Logger.info("Starting container #{name}, #{container_id}")
      {:ok, container_id}
    else
      {:error, reason} ->
        Logger.error("Failed to run the container #{name}, reason #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Starts an already-created container.
  """
  def start(container_id), do: api().start_container(container_id)

  @doc """
  Stops a container and optionally removes it afterwards.

  `params` follows the same options documented on `Dockhand.stop_container/2`.
  """
  def stop(container_id, params) do
    remove? = Map.get(params, :remove?, false)
    stop_timeout = Map.get(params, :stop_timeout, @stop_container_timeout)

    with :ok <- api().stop_container(container_id, timeout_seconds: stop_timeout),
         {:ok, _body} <- wait_stop(container_id) do
      maybe_remove_container(container_id, params, remove?)
    end
  end

  @doc """
  Removes a container by ID.
  """
  def remove(container_id, options \\ []), do: api().remove_container(container_id, options)

  @doc """
  Waits for Docker to report that a container has stopped.
  """
  def wait_stop(container_id, condition \\ "not-running") do
    api().wait_stop_container(container_id, condition)
  end

  @doc """
  Deletes stopped containers using Docker prune filters.
  """
  def delete_stopped(filters \\ %{}), do: api().delete_stopped(filters)

  @doc """
  Waits until a container becomes healthy.

  This variant retries up to 30 times using the configured poll interval.
  """
  def wait_healthy(container_id), do: wait_healthy(container_id, 30, nil)
  def wait_healthy(_container_id, 0, error_acc), do: error_acc || {:error, :healthcheck_timeout}

  @doc """
  Waits until a container becomes healthy, retrying up to `n` times.

  Returns `:ok` when Docker reports a healthy status. Otherwise returns the last
  observed health status, inspect error, `{:error, :missing_healthcheck}`, or
  `{:error, :healthcheck_timeout}`.
  """
  def wait_healthy(container_id, n, _error_acc) do
    case api().inspect_container(container_id) do
      {:ok, json_info} ->
        case health_status(json_info) do
          {:ok, "healthy"} ->
            :ok

          {:ok, status} ->
            Process.sleep(healthcheck_poll_interval_ms())
            wait_healthy(container_id, n - 1, {:error, status})

          {:error, reason} ->
            {:error, reason}
        end

      {:error, reason} = error ->
        Logger.error("Failed to inspect the container #{container_id}, reason #{inspect(reason)}")
        Process.sleep(healthcheck_poll_interval_ms())
        wait_healthy(container_id, n - 1, error)
    end
  end

  defp create_or_pull(container_config, name) do
    case create(container_config, name) do
      {:ok, container_id} ->
        {:ok, container_id}

      {:error, {:http_error, 404, _body}} ->
        Logger.info("Container #{name} image #{container_config.image} is not available locally")

        with :ok <- Dockhand.Images.pull(container_config.image) do
          Logger.info("Successfully pulled the image #{container_config.image}")
          create(container_config, name)
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp maybe_remove_container(container_id, params, true) do
    remove_volume? = Map.get(params, :remove_volume?, false)
    force? = Map.get(params, :force?, true)
    remove(container_id, v: remove_volume?, force: force?)
  end

  defp maybe_remove_container(_container_id, _params, false), do: :ok

  defp health_status(json_info) do
    case get_in(json_info, ["State", "Health", "Status"]) do
      nil -> {:error, :missing_healthcheck}
      status -> {:ok, status}
    end
  end

  defp healthcheck_poll_interval_ms do
    Application.get_env(:dockhand, :healthcheck_poll_interval_ms, 6_000)
  end

  defp api do
    Application.get_env(:dockhand, :api_module, Dockhand.Api)
  end
end
