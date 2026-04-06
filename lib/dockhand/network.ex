defmodule Dockhand.Network do
  @moduledoc """
  Network configuration used when creating Docker networks.
  """

  @enforce_keys [:name]

  defstruct [
    :name
  ]

  @typedoc """
  A Docker network configuration accepted by `Dockhand.new_network/1` and
  `Dockhand.create_network/1`.
  """
  @type t :: %__MODULE__{name: String.t()}

  @doc """
  Builds a network configuration with the given name.
  """
  def new(name, _opts \\ []) do
    %__MODULE__{
      name: name
    }
  end
end
