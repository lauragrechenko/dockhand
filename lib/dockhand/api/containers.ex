defmodule Dockhand.Api.Containers do
  @moduledoc """
  Internal Docker container HTTP wrapper.

  Successful responses are normalized into `:ok`, `{:ok, body}`, or
  `{:ok, resource_id}` tuples. Non-success HTTP responses are returned as
  `{:error, {:http_error, status, body}}`, while adapter failures are returned as
  `{:error, reason}`.
  """

  require Logger

  alias Dockhand.Api.Client

  @doc """
  Sends a Docker container create request.
  """
  def create(container_config, name \\ nil) do
    data = container_create_payload(container_config)

    query = %{name: name} |> remove_nil_values

    case Client.post("/containers/create", data, query: query) do
      {:ok, %{status: 201, body: body}} -> {:ok, body["Id"]}
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Starts a container by ID.
  """
  def start(container_id) do
    case Client.post(
           "/containers/#{container_id}/start",
           %{},
           opts: [adapter: [recv_timeout: default_http_timeout_ms()]]
         ) do
      {:ok, %{status: 204}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Restarts a container.

  Only the Docker `t` timeout parameter is forwarded from `params`.
  """
  def restart(container_id, params) do
    query =
      params
      |> Map.take([:t])
      |> remove_nil_values

    case Client.post("/containers/#{container_id}/restart", %{}, query: query) do
      {:ok, %{status: 204}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Stops a container.

  `:timeout_seconds` controls how long Docker waits before forcefully stopping
  the container.
  """
  def stop(container_id, options \\ []) do
    timeout_seconds = Keyword.get(options, :timeout_seconds, default_stop_container_timeout_s())
    # enough to wait for container timeout
    http_timeout = (timeout_seconds + 1) * 1000

    query = %{t: timeout_seconds} |> remove_nil_values

    case Client.post(
           "/containers/#{container_id}/stop",
           %{},
           query: query,
           opts: [adapter: [recv_timeout: http_timeout]]
         ) do
      {:ok, %{status: status}} when status in [204, 304] -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Removes a container.

  Supported options are `:v`, `:force`, and `:link`.
  """
  def remove(container_id, options) do
    query =
      options
      |> Keyword.take([:v, :force, :link])
      |> Enum.into(%{})
      |> remove_nil_values

    case Client.delete("/containers/#{container_id}",
           query: query,
           opts: [adapter: [recv_timeout: default_http_timeout_ms()]]
         ) do
      {:ok, %{status: 204}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Sends a signal to a running container.
  """
  def kill(container_id, signal \\ "SIGKILL") do
    query = %{signal: signal}

    case Client.post(
           "/containers/#{container_id}/kill",
           %{},
           query: query,
           opts: [adapter: [recv_timeout: default_http_timeout_ms()]]
         ) do
      {:ok, %{status: 204}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Prunes stopped containers using optional Docker prune filters.
  """
  def delete_stopped(filters \\ %{}) do
    query =
      case filters do
        %{} = map when map_size(map) == 0 ->
          %{}

        %{} = map ->
          %{filters: Jason.encode!(map)}
      end

    case Client.post("/containers/prune", %{}, query: query) do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Waits for a container to stop and returns the Docker response body.
  """
  def wait_stop(container_id, condition \\ "not-running") do
    query = %{condition: condition}

    case Client.post(
           "/containers/#{container_id}/wait",
           %{},
           query: query,
           opts: [adapter: [recv_timeout: default_http_timeout_ms()]]
         ) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Fetches `docker inspect` data for a container.
  """
  def inspect(container_id) do
    case Client.get("/containers/#{container_id}/json",
           opts: [adapter: [recv_timeout: default_http_timeout_ms()]]
         ) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  defp container_create_payload(container_config) do
    port_bindings_config =
      container_config.exposed_ports
      |> Enum.map(fn
        {container_port, host_port} -> {container_port, [%{"HostPort" => to_string(host_port)}]}
        port -> {port, [%{"HostPort" => ""}]}
      end)
      |> Enum.into(%{})

    exposed_ports_config =
      container_config.exposed_ports
      |> Enum.map(fn
        {container_port, _host_port} -> {container_port, %{}}
        port -> {port, %{}}
      end)
      |> Enum.into(%{})

    env_config =
      container_config.environment
      |> Enum.map(fn {key, value} -> "#{key}=#{value}" end)

    volume_bindings =
      container_config.bind_mounts
      |> Enum.map(fn volume_binding ->
        "#{volume_binding.host_src}:#{volume_binding.container_dest}:#{volume_binding.options}"
      end)

    %{
      Image: container_config.image,
      Hostname: container_config.hostname,
      Cmd: container_config.cmd,
      ExposedPorts: exposed_ports_config,
      Env: env_config,
      Labels: container_config.labels,
      HostConfig: %{
        RestartPolicy: container_config.restart_policy,
        PortBindings: port_bindings_config,
        Privileged: container_config.privileged,
        Binds: volume_bindings
      }
    }
    |> remove_nil_values
  end

  defp remove_nil_values(map) do
    map
    |> Enum.filter(fn {_, v} -> v != nil end)
    |> Enum.into(%{})
  end

  defp default_http_timeout_ms do
    Application.get_env(:dockhand, :default_docker_http_timeout_ms, 60_000)
  end

  defp default_stop_container_timeout_s do
    Application.get_env(:dockhand, :default_docker_stop_container_timeout_s, 60)
  end
end
