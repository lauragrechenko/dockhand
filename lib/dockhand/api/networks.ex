defmodule Dockhand.Api.Networks do
  @moduledoc """
  Internal Docker network HTTP wrapper.
  """

  alias Dockhand.Api.Client

  @doc """
  Creates a Docker network.
  """
  def create(config) do
    payload = network_create_payload(config)

    case Client.post("/networks/create", payload,
           opts: [adapter: [recv_timeout: default_http_timeout_ms()]]
         ) do
      {:ok, %{status: 201, body: body}} -> {:ok, body["Id"]}
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Connects a container to a Docker network.
  """
  def connect(network_id, container_id, config) do
    payload = network_connect_payload(container_id, config)

    case Client.post("/networks/#{network_id}/connect", payload,
           opts: [adapter: [recv_timeout: default_http_timeout_ms()]]
         ) do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Disconnects a container from a Docker network.
  """
  def disconnect(network_id, container_id, force \\ true) do
    data = %{Container: container_id, Force: force}

    case Client.post(
           "/networks/#{network_id}/disconnect",
           data,
           opts: [adapter: [recv_timeout: default_http_timeout_ms()]]
         ) do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Fetches `docker network inspect` data for a network.
  """
  def inspect(network_id) do
    case Client.get("/networks/#{network_id}") do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Removes a Docker network.
  """
  def remove(network_id) do
    case Client.delete("/networks/#{network_id}") do
      {:ok, %{status: 204}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  defp network_create_payload(config) do
    %{Name: config.name}
  end

  defp network_connect_payload(container_id, _config) do
    %{Container: container_id}
  end

  defp default_http_timeout_ms do
    Application.get_env(:dockhand, :default_docker_http_timeout_ms, 60_000)
  end
end
