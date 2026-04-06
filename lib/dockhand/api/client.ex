defmodule Dockhand.Api.Client do
  @moduledoc """
  Internal Tesla client configuration for talking to the Docker daemon.

  JSON requests go through `get/2`, `post/3`, and `delete/2`. `plain_text/0`
  returns a client without JSON middleware for endpoints such as image pulls.
  """

  alias Dockhand.Api.DockerHost
  alias Dockhand.Api.HackneyHost

  @json_middleware Tesla.Middleware.JSON

  @doc """
  Sends a JSON-enabled GET request to the Docker API.
  """
  def get(path, opts \\ []) do
    Tesla.get(json_client(), path, opts)
  end

  @doc """
  Sends a JSON-enabled POST request to the Docker API.
  """
  def post(path, body, opts \\ []) do
    Tesla.post(json_client(), path, body, opts)
  end

  @doc """
  Sends a JSON-enabled DELETE request to the Docker API.
  """
  def delete(path, opts \\ []) do
    Tesla.delete(json_client(), path, opts)
  end

  @doc """
  Returns a Tesla client configured for Docker endpoints that do not use JSON
  middleware.
  """
  def plain_text do
    Tesla.client(
      [{Tesla.Middleware.BaseUrl, base_url()}],
      adapter()
    )
  end

  defp json_client do
    Tesla.client(
      [{Tesla.Middleware.BaseUrl, base_url()}, @json_middleware],
      adapter()
    )
  end

  defp base_url do
    docker_host() <> "/" <> api_version()
  end

  defp docker_host do
    host = DockerHost.detect()
    HackneyHost.from_docker_host(host)
  end

  defp api_version do
    Application.get_env(:dockhand, :docker_api_ver, "v1.43")
  end

  defp adapter do
    Application.get_env(:dockhand, :tesla_adapter, Tesla.Adapter.Hackney)
  end
end
