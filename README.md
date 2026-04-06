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

## Networked Example

Dockhand also supports the common "create a Docker network, start a few
containers, connect them, and tear everything down" workflow.

```elixir
network = Dockhand.new_network("cluster-test")
{:ok, network_id} = Dockhand.create_network(network)

db_config =
  Dockhand.new_container("postgres:16",
    environment: %{
      "POSTGRES_PASSWORD" => "postgres",
      "POSTGRES_DB" => "app_test"
    },
    exposed_ports: [5432]
  )

app_config =
  Dockhand.new_container("my_app_integration:latest",
    cmd: ["start"],
    environment: %{
      "DATABASE_HOST" => "db",
      "DATABASE_PORT" => "5432"
    },
    restart_policy: %{Name: "always"}
  )

{:ok, db_container} = Dockhand.run_container(db_config, "db")
{:ok, app_container} = Dockhand.run_container(app_config, "app")

:ok = Dockhand.connect_to_network(network_id, db_container, %{})
:ok = Dockhand.connect_to_network(network_id, app_container, %{})

:ok = Dockhand.wait_healthy_container(db_container)

# ... run your test ...

:ok = Dockhand.disconnect_from_network(network_id, app_container)
:ok = Dockhand.disconnect_from_network(network_id, db_container)

:ok = Dockhand.stop_container(app_container, %{remove?: true})
:ok = Dockhand.stop_container(db_container, %{remove?: true, remove_volume?: true})

:ok = Dockhand.remove_network(network_id)
```

In practice, this is the shape Dockhand is good at: simple, explicit setup and
cleanup for a few containers and one or two test networks.

## Configuration

Dockhand talks directly to the Docker HTTP API.

- `DOCKER_HOST` controls which Docker daemon is used.
- If `DOCKER_HOST` is not set, Dockhand defaults to
  `unix:///var/run/docker.sock`.
- `:dockhand, :docker_api_ver` can be used to override the Docker API version.
  The default is `"v1.43"`.

When connecting a container to a network, Docker may accept either a container
ID or a container name, depending on what the daemon can resolve.

## Installation

If Dockhand is published to Hex, consumers can add it like this:

```elixir
def deps do
  [
    {:dockhand, "~> 0.1.0"}
  ]
end
```

Until it is published, use the Git repository instead:

```elixir
def deps do
  [
    {:dockhand, git: "https://github.com/lauragrechenko/dockhand.git", tag: "0.1.0"}
  ]
end
```

## Summary

Dockhand is useful when you want a simple Docker helper for tests and you only
need a few core operations. If you need broad Docker coverage or rich
orchestration features, this library is probably too small by design.
