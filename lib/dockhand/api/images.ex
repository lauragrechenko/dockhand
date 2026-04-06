defmodule Dockhand.Api.Images do
  @moduledoc """
  Internal Docker image HTTP wrapper.
  """

  alias Dockhand.Api.Client

  @one_minute 60_000

  @doc """
  Pulls an image from a registry through the Docker API.

  Untagged image names default to `:latest`. When CI registry credentials are
  present, they are sent through `X-Registry-Auth`.
  """
  def pull(from_image) do
    case Tesla.post(Client.plain_text(), "/images/create", "",
           query: %{fromImage: normalize_image_name(from_image)},
           opts: [adapter: [recv_timeout: @one_minute]],
           headers: registry_auth_headers()
         ) do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  @doc """
  Checks whether an image exists by requesting its Docker inspect payload.
  """
  def inspect(name) do
    case Client.get("/images/#{name}/json") do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status, body: body}} -> {:error, {:http_error, status, body}}
      {:error, message} -> {:error, message}
    end
  end

  defp normalize_image_name(name) do
    case String.contains?(name, ":") do
      true -> name
      false -> "#{name}:latest"
    end
  end

  defp registry_auth_headers do
    case registry_credentials() do
      {:ok, credentials} ->
        [{"X-Registry-Auth", encode_credentials(credentials)}]

      :error ->
        []
    end
  end

  defp registry_credentials do
    with {:ok, registry} <- fetch_env("CI_REGISTRY"),
         {:ok, username} <- fetch_env("CI_REGISTRY_USER"),
         {:ok, password} <- fetch_env("CI_REGISTRY_PASSWORD") do
      {:ok, %{username: username, password: password, email: "", serveraddress: registry}}
    end
  end

  defp fetch_env(name) do
    case System.get_env(name) do
      nil -> :error
      value -> {:ok, value}
    end
  end

  defp encode_credentials(credentials) do
    credentials
    |> Jason.encode!()
    |> Base.url_encode64(padding: true)
  end
end
