defmodule Dockhand.Api.DockerHost do
  @moduledoc """
  Resolves the Docker daemon host used for API requests.

  The value comes from `DOCKER_HOST` when present and otherwise falls back to the
  standard Unix socket path.
  """

  @default_host "unix:///var/run/docker.sock"

  @doc """
  Returns the Docker host URI.
  """
  def detect do
    System.get_env("DOCKER_HOST", @default_host)
  end
end
