defmodule Dockhand.Api do
  @moduledoc """
  Internal facade over the raw Docker HTTP API wrappers.

  Most callers should use `Dockhand` instead of this module directly.
  """
  alias __MODULE__

  # API Containers
  @doc """
  Creates a container through the Docker API.
  """
  defdelegate create_container(container_config, name \\ nil), to: Api.Containers, as: :create

  @doc """
  Starts a container through the Docker API.
  """
  defdelegate start_container(container_id), to: Api.Containers, as: :start

  @doc """
  Stops a container through the Docker API.
  """
  defdelegate stop_container(container_id, options \\ []), to: Api.Containers, as: :stop

  @doc """
  Removes a container through the Docker API.
  """
  defdelegate remove_container(container_id, options \\ []), to: Api.Containers, as: :remove

  @doc """
  Deletes stopped containers through the Docker prune API.
  """
  defdelegate delete_stopped(filters \\ %{}), to: Api.Containers, as: :delete_stopped

  @doc """
  Sends a signal to a container through the Docker API.
  """
  defdelegate kill_container(container_id, signal \\ "SIGKILL"), to: Api.Containers, as: :kill

  @doc """
  Waits for a container to stop through the Docker API.
  """
  defdelegate wait_stop_container(container_id, condition \\ "not-running"),
    to: Api.Containers,
    as: :wait_stop

  @doc """
  Fetches `docker inspect` data for a container.
  """
  defdelegate inspect_container(container_id), to: Api.Containers, as: :inspect

  # API Networks
  @doc """
  Creates a Docker network.
  """
  defdelegate create_network(config), to: Api.Networks, as: :create

  @doc """
  Connects a container to a Docker network.
  """
  defdelegate connect_network(network_id, container_id, config), to: Api.Networks, as: :connect

  @doc """
  Disconnects a container from a Docker network.
  """
  defdelegate disconnect_network(network_id, container_id), to: Api.Networks, as: :disconnect

  @doc """
  Removes a Docker network.
  """
  defdelegate remove_network(network_id), to: Api.Networks, as: :remove

  # API Images
  @doc """
  Pulls an image through the Docker API.
  """
  defdelegate pull_image(from_image), to: Api.Images, as: :pull
end
