defmodule Dockhand.Networks do
  @moduledoc """
  Internal network helpers used by `Dockhand`.
  """

  @doc """
  Creates a Docker network from a `%Dockhand.Network{}` configuration.
  """
  def create(config) do
    api().create_network(config)
  end

  @doc """
  Connects a container to a Docker network.
  """
  def connect(network_id, container_id, config) do
    api().connect_network(network_id, container_id, config)
  end

  @doc """
  Disconnects a container from a Docker network.
  """
  def disconnect(network_id, container_id) do
    api().disconnect_network(network_id, container_id)
  end

  @doc """
  Removes a Docker network.
  """
  def remove(network_id) do
    api().remove_network(network_id)
  end

  defp api, do: Application.get_env(:dockhand, :api_module, Dockhand.Api)
end
