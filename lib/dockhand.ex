defmodule Dockhand do
  @moduledoc """
  High-level helpers for working with disposable Docker resources in tests.

  `Dockhand` is the main entrypoint for building container and network
  configurations, starting containers, waiting for health checks, and managing
  network membership.
  """

  @doc """
  Builds a container configuration.

  This function only returns a `%Dockhand.Container{}` struct. It does not send
  any request to Docker.
  """
  defdelegate new_container(image_repo, opts \\ []), to: Dockhand.Container, as: :new

  @doc """
  Creates and starts a container from `config`.

  If the image is missing locally, Dockhand pulls it once and retries the create
  request.

  Returns `{:ok, container_id}` on success or `{:error, reason}` on failure.
  """
  defdelegate run_container(config, name \\ nil), to: Dockhand.Containers, as: :run

  @doc """
  Waits for a Docker container to report a healthy status.

  Returns `:ok` when Docker reports `State.Health.Status == "healthy"`.
  Otherwise returns the last observed status or error tuple.
  """
  defdelegate wait_healthy_container(container_id), to: Dockhand.Containers, as: :wait_healthy

  @doc """
  Deletes stopped Docker containers, optionally filtered by Docker prune filters.

  `filters` should follow the Docker prune filter format.
  """
  defdelegate delete_stopped_containers(filters \\ %{}),
    to: Dockhand.Containers,
    as: :delete_stopped

  @doc """
  Stops a running Docker container.

  Supported parameters:

  - `:stop_timeout` - seconds to wait before Docker forcefully stops the
    container. Defaults to `30`.
  - `:remove?` - when `true`, removes the container after it stops.
  - `:remove_volume?` - when removing, also deletes anonymous volumes.
  - `:force?` - when removing, forces removal if needed. Defaults to `true`.
  """
  defdelegate stop_container(container_id, params \\ %{}), to: Dockhand.Containers, as: :stop

  @doc """
  Builds a network configuration.

  This function only returns a `%Dockhand.Network{}` struct. It does not send
  any request to Docker.
  """
  defdelegate new_network(name), to: Dockhand.Network, as: :new

  @doc """
  Creates a Docker network from `config`.

  Returns `{:ok, network_id}` on success or `{:error, reason}` on failure.
  """
  defdelegate create_network(config), to: Dockhand.Networks, as: :create

  @doc """
  Connects a container to an existing Docker network.
  """
  defdelegate connect_to_network(network_id, container_id, config),
    to: Dockhand.Networks,
    as: :connect

  @doc """
  Disconnects a container from a Docker network.
  """
  defdelegate disconnect_from_network(network_id, container_id),
    to: Dockhand.Networks,
    as: :disconnect

  @doc """
  Removes a Docker network by ID.
  """
  defdelegate remove_network(network_id), to: Dockhand.Networks, as: :remove
end
