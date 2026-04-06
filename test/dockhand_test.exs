defmodule DockhandTest.FakeApi do
  def create_container(container_config, name) do
    send(self(), {:create_container, container_config, name})
    next_response(:create_container)
  end

  def start_container(container_id) do
    send(self(), {:start_container, container_id})
    next_response(:start_container)
  end

  def stop_container(container_id, options) do
    send(self(), {:stop_container, container_id, options})
    next_response(:stop_container)
  end

  def wait_stop_container(container_id, condition) do
    send(self(), {:wait_stop_container, container_id, condition})
    next_response(:wait_stop_container)
  end

  def remove_container(container_id, options) do
    send(self(), {:remove_container, container_id, options})
    next_response(:remove_container)
  end

  def delete_stopped(filters) do
    send(self(), {:delete_stopped, filters})
    next_response(:delete_stopped)
  end

  def inspect_container(container_id) do
    send(self(), {:inspect_container, container_id})
    next_response(:inspect_container)
  end

  def pull_image(image) do
    send(self(), {:pull_image, image})
    next_response(:pull_image)
  end

  def create_network(config) do
    send(self(), {:create_network, config})
    next_response(:create_network)
  end

  def connect_network(network_id, container_id, config) do
    send(self(), {:connect_network, network_id, container_id, config})
    next_response(:connect_network)
  end

  def disconnect_network(network_id, container_id) do
    send(self(), {:disconnect_network, network_id, container_id})
    next_response(:disconnect_network)
  end

  def remove_network(network_id) do
    send(self(), {:remove_network, network_id})
    next_response(:remove_network)
  end

  defp next_response(key) do
    case Process.get({__MODULE__, key}) do
      [response | rest] ->
        Process.put({__MODULE__, key}, rest)
        response

      nil ->
        raise "missing fake response for #{inspect(key)}"

      response ->
        response
    end
  end
end

defmodule DockhandTest do
  use ExUnit.Case, async: false

  alias Dockhand.Api.DockerHost
  alias Dockhand.Container
  alias Dockhand.Containers
  alias Dockhand.Network

  doctest Dockhand

  setup do
    Application.put_env(:dockhand, :api_module, DockhandTest.FakeApi)
    Application.put_env(:dockhand, :healthcheck_poll_interval_ms, 0)

    on_exit(fn ->
      Application.delete_env(:dockhand, :api_module)
      Application.delete_env(:dockhand, :healthcheck_poll_interval_ms)
    end)

    :ok
  end

  test "new_container keeps labels, hostname, and normalizes integer ports" do
    container =
      Dockhand.new_container("nginx",
        hostname: "web.local",
        exposed_ports: [8080],
        labels: %{"service" => "web"}
      )

    assert %Container{
             image: "nginx",
             hostname: "web.local",
             exposed_ports: ["8080/tcp"],
             labels: %{"service" => "web"}
           } = container
  end

  test "new_container supports omitted opts and preserves tuple and string ports" do
    assert %Container{image: "redis", exposed_ports: []} = Container.new("redis")

    assert %Container{exposed_ports: [{"4000/tcp", 14_000}, "6379/udp"]} =
             Container.new("redis", exposed_ports: [{4000, 14_000}, "6379/udp"])
  end

  test "run returns tagged start errors instead of raising" do
    Process.put({DockhandTest.FakeApi, :create_container}, {:ok, "container-1"})
    Process.put({DockhandTest.FakeApi, :start_container}, {:error, :boom})

    assert {:error, :boom} = Containers.run(%Container{image: "nginx"}, "web")
    assert_received {:create_container, %Container{image: "nginx"}, "web"}
    assert_received {:start_container, "container-1"}
  end

  test "run pulls missing images and retries container creation" do
    Process.put(
      {DockhandTest.FakeApi, :create_container},
      [{:error, {:http_error, 404, %{}}}, {:ok, "container-1"}]
    )

    Process.put({DockhandTest.FakeApi, :pull_image}, :ok)
    Process.put({DockhandTest.FakeApi, :start_container}, :ok)

    assert {:ok, "container-1"} = Containers.run(%Container{image: "nginx"}, "web")
    assert_received {:create_container, %Container{image: "nginx"}, "web"}
    assert_received {:pull_image, "nginx"}
    assert_received {:create_container, %Container{image: "nginx"}, "web"}
    assert_received {:start_container, "container-1"}
  end

  test "stop uses second-based timeout and only removes after wait succeeds" do
    Process.put({DockhandTest.FakeApi, :stop_container}, :ok)
    Process.put({DockhandTest.FakeApi, :wait_stop_container}, {:ok, %{}})
    Process.put({DockhandTest.FakeApi, :remove_container}, :ok)

    assert :ok = Containers.stop("container-1", %{remove?: true})
    assert_received {:stop_container, "container-1", [timeout_seconds: 30]}
    assert_received {:wait_stop_container, "container-1", "not-running"}
    assert_received {:remove_container, "container-1", [v: false, force: true]}
  end

  test "stop propagates wait errors" do
    Process.put({DockhandTest.FakeApi, :stop_container}, :ok)
    Process.put({DockhandTest.FakeApi, :wait_stop_container}, {:error, :still_running})

    assert {:error, :still_running} = Containers.stop("container-1", %{})
    assert_received {:stop_container, "container-1", [timeout_seconds: 30]}
    assert_received {:wait_stop_container, "container-1", "not-running"}
    refute_received {:remove_container, _, _}
  end

  test "wait_healthy reads Docker health from State.Health.Status" do
    Process.put(
      {DockhandTest.FakeApi, :inspect_container},
      {:ok, %{"State" => %{"Health" => %{"Status" => "healthy"}}}}
    )

    assert :ok = Containers.wait_healthy("container-1", 1, nil)
    assert_received {:inspect_container, "container-1"}
  end

  test "wait_healthy retries transitional statuses and returns success once healthy" do
    Process.put(
      {DockhandTest.FakeApi, :inspect_container},
      [
        {:ok, %{"State" => %{"Health" => %{"Status" => "starting"}}}},
        {:ok, %{"State" => %{"Health" => %{"Status" => "healthy"}}}}
      ]
    )

    assert :ok = Containers.wait_healthy("container-1", 2, nil)
    assert_received {:inspect_container, "container-1"}
    assert_received {:inspect_container, "container-1"}
  end

  test "wait_healthy returns a concrete error when no healthcheck exists" do
    Process.put({DockhandTest.FakeApi, :inspect_container}, {:ok, %{"State" => %{}}})

    assert {:error, :missing_healthcheck} = Containers.wait_healthy("container-1", 1, nil)
  end

  test "wait_healthy returns the last inspect error instead of nil" do
    Process.put({DockhandTest.FakeApi, :inspect_container}, {:error, :unreachable})

    assert {:error, :unreachable} = Containers.wait_healthy("container-1", 1, nil)
  end

  test "docker host defaults to the standard docker socket" do
    original_host = System.get_env("DOCKER_HOST")

    on_exit(fn ->
      case original_host do
        nil -> System.delete_env("DOCKER_HOST")
        host -> System.put_env("DOCKER_HOST", host)
      end
    end)

    System.delete_env("DOCKER_HOST")

    assert "unix:///var/run/docker.sock" == DockerHost.detect()
  end

  test "top-level container delegates route through the wrapper modules" do
    Process.put({DockhandTest.FakeApi, :create_container}, {:ok, "container-1"})
    Process.put({DockhandTest.FakeApi, :start_container}, :ok)

    Process.put(
      {DockhandTest.FakeApi, :inspect_container},
      {:ok, %{"State" => %{"Health" => %{"Status" => "healthy"}}}}
    )

    Process.put({DockhandTest.FakeApi, :delete_stopped}, :ok)
    Process.put({DockhandTest.FakeApi, :stop_container}, :ok)
    Process.put({DockhandTest.FakeApi, :wait_stop_container}, {:ok, %{}})

    assert {:ok, "container-1"} = Dockhand.run_container(%Container{image: "nginx"}, "web")
    assert :ok = Dockhand.wait_healthy_container("container-1")
    assert :ok = Dockhand.delete_stopped_containers()
    assert :ok = Dockhand.stop_container("container-1")

    assert_received {:create_container, %Container{image: "nginx"}, "web"}
    assert_received {:start_container, "container-1"}
    assert_received {:inspect_container, "container-1"}
    assert_received {:delete_stopped, %{}}
    assert_received {:stop_container, "container-1", [timeout_seconds: 30]}
    assert_received {:wait_stop_container, "container-1", "not-running"}
  end

  test "top-level network delegates route through the wrapper modules" do
    Process.put({DockhandTest.FakeApi, :create_network}, {:ok, "network-1"})
    Process.put({DockhandTest.FakeApi, :connect_network}, :ok)
    Process.put({DockhandTest.FakeApi, :disconnect_network}, :ok)
    Process.put({DockhandTest.FakeApi, :remove_network}, :ok)

    network = Dockhand.new_network("private")

    assert %Network{name: "private"} = network
    assert {:ok, "network-1"} = Dockhand.create_network(network)
    assert :ok = Dockhand.connect_to_network("network-1", "container-1", %{alias: "db"})
    assert :ok = Dockhand.disconnect_from_network("network-1", "container-1")
    assert :ok = Dockhand.remove_network("network-1")

    assert_received {:create_network, %Network{name: "private"}}
    assert_received {:connect_network, "network-1", "container-1", %{alias: "db"}}
    assert_received {:disconnect_network, "network-1", "container-1"}
    assert_received {:remove_network, "network-1"}
  end
end
