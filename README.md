# Dockhand

Dockhand is a small Elixir library for spinning up simple Docker resources in
tests.

It is intentionally narrow in scope. The goal is not to cover the whole Docker
API or compete with orchestration tools. It provides a small set of helpers for
the common "start a container for a test, wait for it, connect it to a network,
and clean it up" workflow.

## What It Supports

- Building container configs with image, command, environment, labels, bind
  mounts, restart policy, and exposed ports.
- Creating and starting containers.
- Pulling a missing image and retrying container creation once.
- Waiting for container health checks.
- Stopping and optionally removing containers.
- Pruning stopped containers.
- Building, creating, connecting, disconnecting, and removing Docker networks.

## What It Does Not Try To Do

- Full Docker API coverage.
- Docker Compose or higher-level orchestration.
- Container log streaming.
- `docker exec`-style process management.
- Volume lifecycle management beyond bind mounts and optional volume removal on
  container delete.
- Advanced network or runtime configuration.

## Example

```elixir
container =
  Dockhand.new_container("postgres:16",
    environment: %{
      "POSTGRES_PASSWORD" => "postgres",
      "POSTGRES_DB" => "app_test"
    },
    exposed_ports: [5432]
  )

{:ok, container_id} = Dockhand.run_container(container, "test-postgres")
:ok = Dockhand.wait_healthy_container(container_id)

# ... run your test ...

:ok =
  Dockhand.stop_container(container_id, %{
    remove?: true,
    remove_volume?: true
  })
```

## Configuration

Dockhand talks directly to the Docker HTTP API.

- `DOCKER_HOST` controls which Docker daemon is used.
- If `DOCKER_HOST` is not set, Dockhand defaults to
  `unix:///var/run/docker.sock`.
- `:dockhand, :docker_api_ver` can be used to override the Docker API version.
  The default is `"v1.43"`.

## Installation

Add Dockhand to your dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:dockhand, "~> 0.1.0"}
  ]
end
```

## Summary

Dockhand is useful when you want a simple Docker helper for tests and you only
need a few core operations. If you need broad Docker coverage or rich
orchestration features, this library is probably too small by design.
