defmodule Dockhand.Api.HackneyHost do
  @moduledoc """
  Converts Docker host URIs into URLs accepted by Hackney.
  """

  @doc """
  Converts a Docker host URI into a Hackney-compatible base URL.
  """
  def from_docker_host("tcp://" <> tcp_host), do: "http://" <> tcp_host

  def from_docker_host("unix://" <> socket_path),
    do: "http+unix://" <> :uri_string.quote(socket_path)
end
