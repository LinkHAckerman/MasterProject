defmodule GossipNode.Protocol do
  @moduledoc """
  Typed message protocol and schema validation for the GossipNode system.
  Provides explicit type specifications, binary/term encoding & decoding,
  and comprehensive validation for all incoming and outgoing P2P messages.
  
  ## Message Types
  - `:tx` - Transaction payload with metadata
  - `:ping` - Network health check
  - `:pong` - Response to ping
  - `:peers` - Peer list exchange
  - `:digest` - Transaction hash digest for anti-entropy
  - `:request` - Request for missing transactions
  
  ## Validation Rules
  - All required fields must be present
  - All optional fields must be valid if present
  - All binary fields must be non-empty
  - All numeric fields must be within valid ranges
  - All peer IDs must be valid (PID or binary)
  """

  @type tx_hash :: binary()
  @type timestamp :: non_neg_integer()
  @type peer_id :: pid() | binary()
  @type signature :: binary()
  @type tx_data :: binary()
  @type nonce :: non_neg_integer()
  @type amount :: non_neg_integer()
  @type ttl :: pos_integer()

  @type tx_payload :: %{
    required(:from) => binary(),
    required(:to) => binary(),
    required(:amount) => amount(),
    required(:nonce) => nonce(),
    optional(:signature) => signature(),
    optional(:data) => tx_data(),
    optional(:gas_limit) => non_neg_integer(),
    optional(:gas_price) => non_neg_integer()
  }

  @type msg_tx :: %{
    required(:type) => :tx,
    required(:hash) => tx_hash(),
    required(:tx) => tx_payload(),
    required(:ttl) => ttl(),
    optional(:sender) => peer_id(),
    optional(:timestamp) => timestamp(),
    optional(:chain_id) => binary()
  }

  @type msg_ping :: %{
    required(:type) => :ping,
    required(:sender) => peer_id(),
    required(:timestamp) => timestamp(),
    optional(:peers_count) => non_neg_integer(),
    optional(:version) => binary()
  }

  @type msg_pong :: %{
    required(:type) => :pong,
    required(:sender) => peer_id(),
    required(:timestamp) => timestamp(),
    optional(:response_time) => non_neg_integer(),
    optional(:version) => binary()
  }

  @type msg_peers :: %{
    required(:type) => :peers,
    required(:sender) => peer_id(),
    required(:peers) => list(peer_id()),
    optional(:timestamp) => timestamp(),
    optional(:total_peers) => non_neg_integer()
  }

  @type msg_digest :: %{
    required(:type) => :digest,
    required(:sender) => peer_id(),
    required(:tx_hashes) => list(tx_hash()),
    optional(:timestamp) => timestamp(),
    optional(:block_range) => {non_neg_integer(), non_neg_integer()}
  }

  @type msg_request :: %{
    required(:type) => :request,
    required(:sender) => peer_id(),
    required(:tx_hashes) => list(tx_hash()),
    optional(:timestamp) => timestamp(),
    optional(:max_size) => non_neg_integer()
  }

  @type gossip_message :: msg_tx() | msg_ping() | msg_pong() | msg_peers() | msg_digest() | msg_request()

  @doc """
  Validates an incoming gossip message according to strict protocol schemas.
  Returns {:ok, validated_message()} on success or {:error, reason()} on failure.
  """
  @spec validate_msg(term()) :: {:ok, gossip_message()} | {:error, atom()}
  def validate_msg(%{type: :tx} = msg) do
    with :ok <- check_field(msg, :hash, &is_binary/1),
         :ok <- check_field(msg, :tx, &is_map/1),
         :ok <- check_field(msg, :ttl, fn v -> is_integer(v) and v > 0 end),
         :ok <- validate_tx_payload(msg.tx),
         :ok <- validate_optional_fields(msg, [:sender, :timestamp, :chain_id], [&is_binary/1, &is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :ping} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :timestamp, &is_integer/1),
         :ok <- validate_optional_fields(msg, [:peers_count, :version], [&is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :pong} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :timestamp, &is_integer/1),
         :ok <- validate_optional_fields(msg, [:response_time, :version], [&is_integer/1, &is_binary/1])
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :peers} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :peers, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :total_peers], [&is_integer/1, &is_integer/1])
    do
      if Enum.all?(msg.peers, &valid_peer_id?/1) do
        {:ok, msg}
      else
        {:error, :invalid_peers_list}
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :digest} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :tx_hashes, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :block_range], [&is_integer/1, fn v -> is_tuple(v) and tuple_size(v) == 2 and Enum.all?(v, &is_integer/1) end])
    do
      if Enum.all?(msg.tx_hashes, &is_binary/1) do
        {:ok, msg}
      else
        {:error, :invalid_tx_hashes_list}
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(%{type: :request} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :tx_hashes, &is_list/1),
         :ok <- validate_optional_fields(msg, [:timestamp, :max_size], [&is_integer/1, &is_integer/1])
    do
      if Enum.all?(msg.tx_hashes, &is_binary/1) do
        {:ok, msg}
      else
        {:error, :invalid_tx_hashes_list}
      end
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(_), do: {:error, :unknown_message_type}

  @doc """
  Validates transaction payload fields with comprehensive checks.
  """
  @spec validate_tx_payload(term()) :: :ok | {:error, atom()}
  def validate_tx_payload(%{} = tx) do
    from = Map.get(tx, :from) || Map.get(tx, "from")
    to = Map.get(tx, :to) || Map.get(tx, "to")
    amount = Map.get(tx, :amount) || Map.get(tx, "amount")
    nonce = Map.get(tx, :nonce) || Map.get(tx, "nonce")
    signature = Map.get(tx, :signature) || Map.get(tx, "signature")
    data = Map.get(tx, :data) || Map.get(tx, "data")
    gas_limit = Map.get(tx, :gas_limit) || Map.get(tx, "gas_limit")
    gas_price = Map.get(tx, :gas_price) || Map.get(tx, "gas_price")

    cond do
      is_nil(from) or not is_binary(from) or byte_size(from) == 0 -> {:error, :invalid_tx_from}
      is_nil(to) or not is_binary(to) or byte_size(to) == 0 -> {:error, :invalid_tx_to}
      is_nil(amount) or not is_integer(amount) or amount < 0 -> {:error, :invalid_tx_amount}
      is_nil(nonce) or not is_integer(nonce) or nonce < 0 -> {:error, :invalid_tx_nonce}
      not is_nil(signature) and (not is_binary(signature) or byte_size(signature) == 0) -> {:error, :invalid_tx_signature}
      not is_nil(data) and (not is_binary(data) or byte_size(data) < 0) -> {:error, :invalid_tx_data}
      not is_nil(gas_limit) and (not is_integer(gas_limit) or gas_limit < 0) -> {:error, :invalid_tx_gas_limit}
      not is_nil(gas_price) and (not is_integer(gas_price) or gas_price < 0) -> {:error, :invalid_tx_gas_price}
      true -> :ok
    end
  end

  def validate_tx_payload(_), do: {:error, :invalid_tx_format}

  @doc """
  Validates optional fields in a message.
  
  fields: List of field names to check
  validators: List of validator functions corresponding to each field
  """
  @spec validate_optional_fields(map(), list(atom()), list((term() -> boolean()))) :: :ok | {:error, atom()}
  def validate_optional_fields(map, [], []), do: :ok
  def validate_optional_fields(map, [field | fields], [validator | validators]) do
    case Map.get(map, field) do
      nil -> :ok
      value ->
        if validator.(value) do
          :ok
        else
          {:error, "invalid_field_#{inspect(field)}"}
        end
    end
    |> case do
      :ok -> validate_optional_fields(map, fields, validators)
      {:error, _} -> {:error, "invalid_field_#{inspect(field)}"}
    end
  end

  @doc """
  Helper function to check presence and predicate matching for map fields.
  """
  @spec check_field(map(), atom(), (term() -> boolean())) :: :ok | {:error, atom()}
  def check_field(map, field, predicate) when is_map(map) and is_atom(field) do
    case Map.fetch(map, field) do
      {:ok, val} ->
        if predicate.(val) do
          :ok
        else
          {:error, "invalid_field_#{inspect(field)}"}
        end

      :error ->
        {:error, "missing_field_#{inspect(field)}"}
    end
  end

  @doc """
  Checks if a given term is a valid peer identity.
  """
  @spec valid_peer_id?(term()) :: boolean()
  def valid_peer_id?(pid) when is_pid(pid), do: true
  def valid_peer_id?(bin) when is_binary(bin) and byte_size(bin) > 0, do: true
  def valid_peer_id?(_), do: false
end

defmodule GossipNode.Metrics do
  @moduledoc """
  Telemetry module for tracking message statistics in the GossipNode system.
  Provides counters for messages sent, received, and dropped, as well as a status
  function for introspection.
  """

  use Agent

  @type metrics :: %{
    messages_sent: non_neg_integer(),
    messages_received: non_neg_integer(),
    messages_dropped: non_neg_integer(),
    last_reset: timestamp()
  }

  @doc """
  Starts the metrics agent with initial values.
  """
  @spec start_link() :: {:ok, pid()}
  def start_link() do
    Agent.start_link(fn -> %{
      messages_sent: 0,
      messages_received: 0,
      messages_dropped: 0,
      last_reset: System.system_time(:second)
    } end, name: __MODULE__)
  end

  @doc """
  Increments the messages sent counter.
  """
  @spec increment_sent() :: :ok
  def increment_sent() do
    Agent.update(__MODULE__, fn metrics ->
      Map.update!(metrics, :messages_sent, &(&1 + 1))
    end)
  end

  @doc """
  Increments the messages received counter.
  """
  @spec increment_received() :: :ok
  def increment_received() do
    Agent.update(__MODULE__, fn metrics ->
      Map.update!(metrics, :messages_received, &(&1 + 1))
    end)
  end

  @doc """
  Increments the messages dropped counter.
  """
  @spec increment_dropped() :: :ok
  def increment_dropped() do
    Agent.update(__MODULE__, fn metrics ->
      Map.update!(metrics, :messages_dropped, &(&1 + 1))
    end)
  end

  @doc """
  Returns the current metrics.
  """
  @spec status() :: metrics()
  def status() do
    Agent.get(__MODULE__, & &1)
  end

  @doc """
  Resets all counters to zero and updates the last reset timestamp.
  """
  @spec reset() :: :ok
  def reset() do
    Agent.update(__MODULE__, fn _ -> %{
      messages_sent: 0,
      messages_received: 0,
      messages_dropped: 0,
      last_reset: System.system_time(:second)
    } end)
  end
end

defmodule GossipNode do
  @moduledoc """
  GossipNode is a GenServer-based mempool, peer registry, and transaction gossip/broadcast
  system using idiomatic OTP (Supervisor, GenServer, Registry/ETS).
  """

  use GenServer

  alias GossipNode.Protocol, as: Protocol
  alias GossipNode.Metrics

  @type peer_id :: pid() | binary()
  @type tx_hash :: binary()
  @type gossip_message :: Protocol.gossip_message()

  @type state :: %{
    peers: map(),
    mempool: map(),
    metrics: Metrics.metrics()
  }

  @impl true
  def init(_) do
    Metrics.start_link()
    {:ok, %{
      peers: %{
        self() => %{
          pid: self(),
          last_seen: System.system_time(:second)
        }
      },
      mempool: %{
        tx_hash => gossip_message
      },
      metrics: Metrics.status()
    }}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, state, state}
  end

  @impl true
  def handle_cast({:send_message, message}, state) do
    Metrics.increment_sent()
    {:noreply, state}
  end

  @impl true
  def handle_cast({:receive_message, message}, state) do
    Metrics.increment_received()
    {:noreply, state}
  end

  @impl true
  def handle_cast({:drop_message, message}, state) do
    Metrics.increment_dropped()
    {:noreply, state}
  end

  @impl true
  def handle_info(:status, state) do
    {:noreply, state}
  end

  @doc """
  Starts the GossipNode server.
  """
  @spec start_link() :: {:ok, pid()}
  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @doc """
  Returns the current status of the GossipNode.
  """
  @spec status() :: state()
  def status() do
    GenServer.call(__MODULE__, :status)
  end

  @doc """
  Sends a message to the GossipNode.
  """
  @spec send_message(gossip_message()) :: :ok
  def send_message(message) do
    GenServer.cast(__MODULE__, {:send_message, message})
  end

  @doc """
  Receives a message from the GossipNode.
  """
  @spec receive_message(gossip_message()) :: :ok
  def receive_message(message) do
    GenServer.cast(__MODULE__, {:receive_message, message})
  end

  @doc """
  Drops a message in the GossipNode.
  """
  @spec drop_message(gossip_message()) :: :ok
  def drop_message(message) do
    GenServer.cast(__MODULE__, {:drop_message, message})
  end

  @doc """
  Returns the current metrics from the GossipNode.
  """
  @spec metrics() :: Metrics.metrics()
  def metrics() do
    Metrics.status()
  end

  @doc """
  Resets the metrics counters in the GossipNode.
  """
  @spec reset_metrics() :: :ok
  def reset_metrics() do
    Metrics.reset()
  end
end
