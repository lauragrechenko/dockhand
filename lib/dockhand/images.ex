defmodule Dockhand.Images do
  @moduledoc """
  Internal image helpers used by `Dockhand`.
  """

  @doc """
  Pulls an image from a Docker registry.

  Untagged image names default to `:latest`.
  """
  def pull(name) do
    api().pull_image(name)
  end

  defp api, do: Application.get_env(:dockhand, :api_module, Dockhand.Api)
end
