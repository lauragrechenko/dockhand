defmodule Dockhand.Container do
  @moduledoc """
  Container configuration used when creating Docker containers.

  The struct mirrors the subset of Docker's container create payload that
  Dockhand supports.
  """
  alias Dockhand.Container

  @enforce_keys [:image]

  defstruct [
    :image,
    hostname: nil,
    cmd: nil,
    environment: %{},
    exposed_ports: [],
    privileged: false,
    bind_mounts: [],
    labels: %{},
    restart_policy: %{}
  ]

  @typedoc """
  A container configuration accepted by `Dockhand.new_container/2` and
  `Dockhand.run_container/2`.
  """
  @type t :: %__MODULE__{
          image: String.t(),
          hostname: String.t() | nil,
          cmd: String.t(),
          environment: map(),
          exposed_ports: list(),
          privileged: boolean(),
          bind_mounts: list(),
          labels: map(),
          restart_policy: map()
        }

  @doc """
  Builds a container configuration from an image name.

  ## Options

  - `:bind_mounts` is a list of maps with `:host_src`, `:container_dest`, and
    `:options`.
  - `:cmd` overrides the container command.
  - `:environment` is a map of environment variables.
  - `:hostname` sets the container hostname.
  - `:exposed_ports` accepts port strings such as `"5432/tcp"`, integers such as
    `5432`, or `{container_port, host_port}` tuples.
  - `:labels` is a map of Docker labels.
  - `:privileged` enables Docker privileged mode. Defaults to `false`.
  - `:restart_policy` sets Docker restart policy fields.

  Integer ports are normalized to TCP port strings.
  """
  def new(image, opts \\ []) do
    exposed_ports =
      Keyword.get(opts, :exposed_ports, [])
      |> Enum.map(&set_protocol_to_tcp_if_not_specified/1)

    %Container{
      image: image,
      bind_mounts: opts[:bind_mounts] || [],
      cmd: opts[:cmd],
      environment: opts[:environment] || %{},
      hostname: opts[:hostname],
      exposed_ports: exposed_ports,
      labels: opts[:labels] || %{},
      privileged: opts[:privileged] || false,
      restart_policy: opts[:restart_policy] || %{}
    }
  end

  defp set_protocol_to_tcp_if_not_specified(port) when is_binary(port), do: port

  defp set_protocol_to_tcp_if_not_specified({port, host_port}) when is_integer(port),
    do: {"#{port}/tcp", host_port}

  defp set_protocol_to_tcp_if_not_specified(port) when is_integer(port), do: "#{port}/tcp"
end
