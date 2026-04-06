defmodule DockhandApiTest do
  use ExUnit.Case, async: false

  import Tesla.Mock

  alias Dockhand.Api
  alias Dockhand.Api.Client
  alias Dockhand.Api.Containers, as: ContainersApi
  alias Dockhand.Api.HackneyHost
  alias Dockhand.Api.Images, as: ImagesApi
  alias Dockhand.Api.Networks, as: NetworksApi
  alias Dockhand.Container
  alias Dockhand.Network

  @app_env_keys [
    :docker_api_ver,
    :default_docker_http_timeout_ms,
    :default_docker_stop_container_timeout_s,
    :tesla_adapter
  ]
  @system_env_keys ["DOCKER_HOST", "CI_REGISTRY", "CI_REGISTRY_USER", "CI_REGISTRY_PASSWORD"]

  setup do
    app_env = Map.new(@app_env_keys, &{&1, Application.get_env(:dockhand, &1, :unset)})
    system_env = Map.new(@system_env_keys, &{&1, System.get_env(&1)})

    Application.put_env(:dockhand, :docker_api_ver, "v9.99")
    Application.put_env(:dockhand, :default_docker_http_timeout_ms, 1_234)
    Application.put_env(:dockhand, :default_docker_stop_container_timeout_s, 7)
    Application.put_env(:dockhand, :tesla_adapter, Tesla.Mock)
    System.put_env("DOCKER_HOST", "tcp://docker.test:2375")

    Enum.each(["CI_REGISTRY", "CI_REGISTRY_USER", "CI_REGISTRY_PASSWORD"], &System.delete_env/1)

    on_exit(fn ->
      Enum.each(app_env, fn
        {key, :unset} -> Application.delete_env(:dockhand, key)
        {key, value} -> Application.put_env(:dockhand, key, value)
      end)

      Enum.each(system_env, fn
        {key, nil} -> System.delete_env(key)
        {key, value} -> System.put_env(key, value)
      end)
    end)

    :ok
  end

  test "client builds requests from DOCKER_HOST and api version" do
    mock(fn
      %Tesla.Env{method: :get, url: "http://docker.test:2375/v9.99/_ping"} ->
        %Tesla.Env{status: 200, body: %{"ok" => true}}
    end)

    assert {:ok, %Tesla.Env{status: 200, body: %{"ok" => true}}} = Client.get("/_ping")
  end

  test "hackney host converts tcp and unix docker hosts" do
    assert "http://docker.internal:2375" ==
             HackneyHost.from_docker_host("tcp://docker.internal:2375")

    assert "http+unix://%2Ftmp%2Fdocker.sock" ==
             HackneyHost.from_docker_host("unix:///tmp/docker.sock")
  end

  test "api create_container builds the Docker payload and returns the id" do
    container = %Container{
      image: "postgres:16",
      hostname: "db.local",
      cmd: "postgres -c fsync=off",
      environment: %{"POSTGRES_DB" => "dockhand"},
      exposed_ports: [{"5432/tcp", 15_432}, "8080/tcp"],
      privileged: true,
      bind_mounts: [
        %{host_src: "/tmp/data", container_dest: "/var/lib/postgresql/data", options: "rw"}
      ],
      labels: %{"service" => "db"},
      restart_policy: %{"Name" => "always"}
    }

    mock(fn %Tesla.Env{} = env ->
      assert env.method == :post
      assert env.url == "http://docker.test:2375/v9.99/containers/create"
      assert normalize_query(env.query) == %{"name" => "db"}

      assert decode_body(env.body) == %{
               "Cmd" => "postgres -c fsync=off",
               "Env" => ["POSTGRES_DB=dockhand"],
               "ExposedPorts" => %{"5432/tcp" => %{}, "8080/tcp" => %{}},
               "Hostname" => "db.local",
               "HostConfig" => %{
                 "Binds" => ["/tmp/data:/var/lib/postgresql/data:rw"],
                 "PortBindings" => %{
                   "5432/tcp" => [%{"HostPort" => "15432"}],
                   "8080/tcp" => [%{"HostPort" => ""}]
                 },
                 "Privileged" => true,
                 "RestartPolicy" => %{"Name" => "always"}
               },
               "Image" => "postgres:16",
               "Labels" => %{"service" => "db"}
             }

      %Tesla.Env{status: 201, body: %{"Id" => "container-1"}}
    end)

    assert {:ok, "container-1"} = Api.create_container(container, "db")
  end

  test "api create_container surfaces adapter errors" do
    mock(fn _env -> {:error, :econnrefused} end)

    assert {:error, :econnrefused} = Api.create_container(%Container{image: "nginx"})
  end

  test "api start_container surfaces http errors" do
    mock(fn %Tesla.Env{} = env ->
      assert env.method == :post
      assert env.url == "http://docker.test:2375/v9.99/containers/container-1/start"
      %Tesla.Env{status: 500, body: %{"message" => "boom"}}
    end)

    assert {:error, {:http_error, 500, %{"message" => "boom"}}} =
             Api.start_container("container-1")
  end

  test "api containers restart keeps only the timeout parameter" do
    mock(fn %Tesla.Env{} = env ->
      assert env.method == :post
      assert env.url == "http://docker.test:2375/v9.99/containers/container-1/restart"
      assert normalize_query(env.query) == %{"t" => 5}
      %Tesla.Env{status: 204, body: nil}
    end)

    assert :ok = ContainersApi.restart("container-1", %{t: 5, ignored: 10, optional: nil})
  end

  test "api containers restart surfaces adapter errors" do
    mock(fn _env -> {:error, :timeout} end)

    assert {:error, :timeout} = ContainersApi.restart("container-1", %{t: 5})
  end

  test "api stop_container uses the configured default timeout" do
    mock(fn %Tesla.Env{} = env ->
      assert env.method == :post
      assert env.url == "http://docker.test:2375/v9.99/containers/container-1/stop"
      assert normalize_query(env.query) == %{"t" => 7}
      %Tesla.Env{status: 304, body: nil}
    end)

    assert :ok = Api.stop_container("container-1")
  end

  test "api containers stop surfaces http errors" do
    mock(fn _env -> %Tesla.Env{status: 409, body: %{"message" => "still running"}} end)

    assert {:error, {:http_error, 409, %{"message" => "still running"}}} =
             ContainersApi.stop("container-1", timeout_seconds: 2)
  end

  test "api remove_container keeps only supported query flags" do
    mock(fn %Tesla.Env{} = env ->
      assert env.method == :delete
      assert env.url == "http://docker.test:2375/v9.99/containers/container-1"
      assert normalize_query(env.query) == %{"force" => false, "link" => true, "v" => true}
      %Tesla.Env{status: 204, body: nil}
    end)

    assert :ok = Api.remove_container("container-1", v: true, force: false, link: true, noise: 1)
  end

  test "api kill_container sends the requested signal" do
    mock(fn %Tesla.Env{} = env ->
      assert env.method == :post
      assert env.url == "http://docker.test:2375/v9.99/containers/container-1/kill"
      assert normalize_query(env.query) == %{"signal" => "SIGTERM"}
      %Tesla.Env{status: 204, body: nil}
    end)

    assert :ok = Api.kill_container("container-1", "SIGTERM")
  end

  test "api delete_stopped handles empty and encoded filters" do
    parent = self()

    mock(fn %Tesla.Env{} = env ->
      send(parent, {:prune_query, normalize_query(env.query)})

      case normalize_query(env.query) do
        %{"filters" => filters} ->
          assert Jason.decode!(filters) == %{"label" => ["suite=test"]}
          %Tesla.Env{status: 500, body: %{"message" => "failed"}}

        %{} ->
          %Tesla.Env{status: 200, body: %{}}
      end
    end)

    assert :ok = Api.delete_stopped()
    assert_received {:prune_query, %{}}

    assert {:error, {:http_error, 500, %{"message" => "failed"}}} =
             ContainersApi.delete_stopped(%{"label" => ["suite=test"]})

    assert_received {:prune_query, %{"filters" => _filters}}
  end

  test "api wait_stop_container returns the response body" do
    mock(fn %Tesla.Env{} = env ->
      assert env.method == :post
      assert env.url == "http://docker.test:2375/v9.99/containers/container-1/wait"
      assert normalize_query(env.query) == %{"condition" => "removed"}
      %Tesla.Env{status: 200, body: %{"StatusCode" => 0}}
    end)

    assert {:ok, %{"StatusCode" => 0}} = Api.wait_stop_container("container-1", "removed")
  end

  test "api inspect_container surfaces adapter errors" do
    mock(fn _env -> {:error, :nxdomain} end)

    assert {:error, :nxdomain} = Api.inspect_container("container-1")
  end

  test "api containers cover remaining success and error branches" do
    mock(fn %Tesla.Env{} = env ->
      case {env.method, env.url} do
        {:post, "http://docker.test:2375/v9.99/containers/create"} ->
          %Tesla.Env{status: 409, body: %{"message" => "already exists"}}

        {:post, "http://docker.test:2375/v9.99/containers/start-ok/start"} ->
          %Tesla.Env{status: 204, body: nil}

        {:post, "http://docker.test:2375/v9.99/containers/start-error/start"} ->
          {:error, :closed}

        {:post, "http://docker.test:2375/v9.99/containers/restart-http/restart"} ->
          %Tesla.Env{status: 500, body: %{"message" => "restart failed"}}

        {:post, "http://docker.test:2375/v9.99/containers/stop-error/stop"} ->
          {:error, :timeout}

        {:delete, "http://docker.test:2375/v9.99/containers/remove-error"} ->
          {:error, :gone}

        {:post, "http://docker.test:2375/v9.99/containers/kill-http/kill"} ->
          %Tesla.Env{status: 409, body: %{"message" => "cannot kill"}}

        {:post, "http://docker.test:2375/v9.99/containers/kill-error/kill"} ->
          {:error, :closed}

        {:post, "http://docker.test:2375/v9.99/containers/prune"} ->
          {:error, :offline}

        {:post, "http://docker.test:2375/v9.99/containers/wait-http/wait"} ->
          %Tesla.Env{status: 400, body: %{"message" => "bad condition"}}

        {:post, "http://docker.test:2375/v9.99/containers/wait-error/wait"} ->
          {:error, :closed}

        {:get, "http://docker.test:2375/v9.99/containers/inspect-ok/json"} ->
          %Tesla.Env{status: 200, body: %{"Id" => "inspect-ok"}}

        {:get, "http://docker.test:2375/v9.99/containers/inspect-http/json"} ->
          %Tesla.Env{status: 404, body: %{"message" => "missing"}}
      end
    end)

    assert {:error, {:http_error, 409, %{"message" => "already exists"}}} =
             ContainersApi.create(%Container{image: "nginx"})

    assert :ok = ContainersApi.start("start-ok")
    assert {:error, :closed} = ContainersApi.start("start-error")

    assert {:error, {:http_error, 500, %{"message" => "restart failed"}}} =
             ContainersApi.restart("restart-http", %{t: 2})

    assert {:error, :timeout} = ContainersApi.stop("stop-error")
    assert {:error, :gone} = ContainersApi.remove("remove-error", [])

    assert {:error, {:http_error, 409, %{"message" => "cannot kill"}}} =
             ContainersApi.kill("kill-http")

    assert {:error, :closed} = ContainersApi.kill("kill-error", "SIGTERM")
    assert {:error, :offline} = ContainersApi.delete_stopped()

    assert {:error, {:http_error, 400, %{"message" => "bad condition"}}} =
             ContainersApi.wait_stop("wait-http")

    assert {:error, :closed} = ContainersApi.wait_stop("wait-error", "removed")
    assert {:ok, %{"Id" => "inspect-ok"}} = ContainersApi.inspect("inspect-ok")

    assert {:error, {:http_error, 404, %{"message" => "missing"}}} =
             ContainersApi.inspect("inspect-http")
  end

  test "api network functions build expected payloads" do
    parent = self()

    mock(fn %Tesla.Env{} = env ->
      send(parent, {:network_request, env.method, env.url, env.body})

      cond do
        env.url =~ "/networks/create" ->
          assert decode_body(env.body) == %{"Name" => "private"}
          %Tesla.Env{status: 201, body: %{"Id" => "network-1"}}

        env.url =~ "/networks/network-1/connect" ->
          assert decode_body(env.body) == %{"Container" => "container-1"}
          %Tesla.Env{status: 200, body: %{}}

        env.url =~ "/networks/network-1/disconnect" ->
          assert decode_body(env.body) == %{"Container" => "container-1", "Force" => true}
          %Tesla.Env{status: 200, body: %{}}

        env.url =~ "/networks/network-1" and env.method == :delete ->
          %Tesla.Env{status: 204, body: nil}
      end
    end)

    assert {:ok, "network-1"} = Api.create_network(%Network{name: "private"})
    assert :ok = Api.connect_network("network-1", "container-1", %{alias: "db"})
    assert :ok = Api.disconnect_network("network-1", "container-1")
    assert :ok = Api.remove_network("network-1")

    assert_received {:network_request, :post, "http://docker.test:2375/v9.99/networks/create", _}

    assert_received {:network_request, :post,
                     "http://docker.test:2375/v9.99/networks/network-1/connect", _}

    assert_received {:network_request, :post,
                     "http://docker.test:2375/v9.99/networks/network-1/disconnect", _}

    assert_received {:network_request, :delete,
                     "http://docker.test:2375/v9.99/networks/network-1", _}
  end

  test "api networks cover remaining success and error branches" do
    mock(fn %Tesla.Env{} = env ->
      case {env.method, env.url} do
        {:post, "http://docker.test:2375/v9.99/networks/create"} ->
          case decode_body(env.body)["Name"] do
            "http-error" -> %Tesla.Env{status: 500, body: %{"message" => "create failed"}}
            "adapter-error" -> {:error, :closed}
          end

        {:post, "http://docker.test:2375/v9.99/networks/net-http/connect"} ->
          %Tesla.Env{status: 500, body: %{"message" => "connect failed"}}

        {:post, "http://docker.test:2375/v9.99/networks/net-error/connect"} ->
          {:error, :closed}

        {:post, "http://docker.test:2375/v9.99/networks/net-error/disconnect"} ->
          {:error, :closed}

        {:get, "http://docker.test:2375/v9.99/networks/net-ok"} ->
          %Tesla.Env{status: 200, body: %{"Id" => "net-ok"}}

        {:get, "http://docker.test:2375/v9.99/networks/net-http"} ->
          %Tesla.Env{status: 404, body: %{"message" => "missing"}}

        {:delete, "http://docker.test:2375/v9.99/networks/net-http-remove"} ->
          %Tesla.Env{status: 409, body: %{"message" => "in use"}}

        {:delete, "http://docker.test:2375/v9.99/networks/net-error-remove"} ->
          {:error, :closed}
      end
    end)

    assert {:error, {:http_error, 500, %{"message" => "create failed"}}} =
             NetworksApi.create(%Network{name: "http-error"})

    assert {:error, :closed} = NetworksApi.create(%Network{name: "adapter-error"})

    assert {:error, {:http_error, 500, %{"message" => "connect failed"}}} =
             NetworksApi.connect("net-http", "container-1", %{})

    assert {:error, :closed} = NetworksApi.connect("net-error", "container-1", %{})
    assert {:error, :closed} = NetworksApi.disconnect("net-error", "container-1")
    assert {:ok, %{"Id" => "net-ok"}} = NetworksApi.inspect("net-ok")

    assert {:error, {:http_error, 404, %{"message" => "missing"}}} =
             NetworksApi.inspect("net-http")

    assert {:error, {:http_error, 409, %{"message" => "in use"}}} =
             NetworksApi.remove("net-http-remove")

    assert {:error, :closed} = NetworksApi.remove("net-error-remove")
  end

  test "api networks inspect and disconnect surface errors" do
    parent = self()

    mock(fn %Tesla.Env{} = env ->
      send(parent, {:network_query, normalize_query(env.query)})

      cond do
        env.url =~ "/disconnect" ->
          %Tesla.Env{status: 500, body: %{"message" => "disconnect failed"}}

        env.url =~ "/networks/network-1" ->
          {:error, :closed}
      end
    end)

    assert {:error, {:http_error, 500, %{"message" => "disconnect failed"}}} =
             NetworksApi.disconnect("network-1", "container-1", false)

    assert_received {:network_query, %{}}
    assert {:error, :closed} = NetworksApi.inspect("network-1")
  end

  test "api images pull adds latest for untagged images and omits auth headers by default" do
    mock(fn %Tesla.Env{} = env ->
      assert env.method == :post
      assert env.url == "http://docker.test:2375/v9.99/images/create"
      assert normalize_query(env.query) == %{"fromImage" => "nginx:latest"}
      assert header(env.headers, "x-registry-auth") == nil
      assert env.body == ""
      %Tesla.Env{status: 200, body: ""}
    end)

    assert :ok = Api.pull_image("nginx")
  end

  test "api images pull sends registry auth when credentials are present" do
    System.put_env("CI_REGISTRY", "registry.example.com")
    System.put_env("CI_REGISTRY_USER", "dockhand")
    System.put_env("CI_REGISTRY_PASSWORD", "secret")

    mock(fn %Tesla.Env{} = env ->
      encoded_auth = header(env.headers, "x-registry-auth")
      assert normalize_query(env.query) == %{"fromImage" => "registry.example.com/app:1.0"}

      assert encoded_auth
             |> Base.url_decode64!(padding: true)
             |> Jason.decode!() == %{
               "email" => "",
               "password" => "secret",
               "serveraddress" => "registry.example.com",
               "username" => "dockhand"
             }

      %Tesla.Env{status: 200, body: ""}
    end)

    assert :ok = ImagesApi.pull("registry.example.com/app:1.0")
  end

  test "api images inspect surfaces http errors" do
    mock(fn %Tesla.Env{} = env ->
      assert env.method == :get
      assert env.url == "http://docker.test:2375/v9.99/images/app:1.0/json"
      %Tesla.Env{status: 404, body: %{"message" => "not found"}}
    end)

    assert {:error, {:http_error, 404, %{"message" => "not found"}}} =
             ImagesApi.inspect("app:1.0")
  end

  test "api images cover remaining success and error branches" do
    mock(fn %Tesla.Env{} = env ->
      case {env.method, env.url} do
        {:post, "http://docker.test:2375/v9.99/images/create"} ->
          case normalize_query(env.query)["fromImage"] do
            "http-error:latest" -> %Tesla.Env{status: 500, body: %{"message" => "pull failed"}}
            "adapter-error:latest" -> {:error, :closed}
          end

        {:get, "http://docker.test:2375/v9.99/images/app-ok/json"} ->
          %Tesla.Env{status: 200, body: %{}}

        {:get, "http://docker.test:2375/v9.99/images/app-error/json"} ->
          {:error, :closed}
      end
    end)

    assert {:error, {:http_error, 500, %{"message" => "pull failed"}}} =
             ImagesApi.pull("http-error")

    assert {:error, :closed} = ImagesApi.pull("adapter-error")
    assert :ok = ImagesApi.inspect("app-ok")
    assert {:error, :closed} = ImagesApi.inspect("app-error")
  end

  defp normalize_query(nil), do: %{}

  defp normalize_query(query) do
    Enum.into(query, %{}, fn {key, value} -> {to_string(key), value} end)
  end

  defp decode_body(body) when is_binary(body), do: Jason.decode!(body)
  defp decode_body(body), do: body

  defp header(headers, name) do
    Enum.find_value(headers, fn {key, value} ->
      if String.downcase(key) == String.downcase(name), do: value
    end)
  end
end
