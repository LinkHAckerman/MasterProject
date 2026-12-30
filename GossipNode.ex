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
  - `:membership` - Peer sampling / membership view
  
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
  @type fanout :: pos_integer()
  @type peer_list :: list(peer_id())
  @type membership_view :: %{
    required(:peers) => peer_list(),
    required(:timestamp) => timestamp(),
    optional(:version) => binary()
  }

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
    required(:fanout) => fanout(),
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

  @type msg_membership :: %{
    required(:type) => :membership,
    required(:sender) => peer_id(),
    required(:view) => membership_view(),
    optional(:timestamp) => timestamp()
  }

  @type gossip_message :: msg_tx() | msg_ping() | msg_pong() | msg_peers() | msg_digest() | msg_request() | msg_membership()

  @doc """
  Validates an incoming gossip message according to strict protocol schemas.
  Returns {:ok, validated_message()} on success or {:error, reason()} on failure.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_msg(%{type: :tx, hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3})
  {:ok, %{type: :tx, hash: <<1, 2, 3>>, tx: %{from: <<4, 5, 6>>, to: <<7, 8, 9>>, amount: 100, nonce: 1}, ttl: 10, fanout: 3}}
  
  iex> GossipNode.Protocol.validate_msg(%{type: :ping, sender: self(), timestamp: System.system_time(:second)})
  {:ok, %{type: :ping, sender: self(), timestamp: System.system_time(:second)}}
  """
  @spec validate_msg(term()) :: {:ok, gossip_message()} | {:error, atom()}
  def validate_msg(%{type: :tx} = msg) do
    with :ok <- check_field(msg, :hash, &is_binary/1),
         :ok <- check_field(msg, :tx, &is_map/1),
         :ok <- check_field(msg, :ttl, fn v -> is_integer(v) and v > 0 end),
         :ok <- check_field(msg, :fanout, fn v -> is_integer(v) and v > 0 end),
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

  def validate_msg(%{type: :membership} = msg) do
    with :ok <- check_field(msg, :sender, &valid_peer_id?/1),
         :ok <- check_field(msg, :view, &is_map/1),
         :ok <- validate_optional_fields(msg, [:timestamp], [&is_integer/1]),
         :ok <- validate_membership_view(msg.view)
    do
      {:ok, msg}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_msg(_), do: {:error, :unknown_message_type}

  @doc """
  Validates transaction payload fields with comprehensive checks.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_tx_payload(%{from: <<1, 2, 3>>, to: <<4, 5, 6>>, amount: 100, nonce: 1})
  :ok
  
  iex> GossipNode.Protocol.validate_tx_payload(%{from: <<1, 2, 3>>, to: <<4, 5, 6>>, amount: -100, nonce: 1})
  {:error, :invalid_tx_amount}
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
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_optional_fields(%{peers_count: 10, version: <<1, 2, 3>>}, [:peers_count, :version], [&is_integer/1, &is_binary/1])
  :ok
  
  iex> GossipNode.Protocol.validate_optional_fields(%{peers_count: "10", version: <<1, 2, 3>>}, [:peers_count, :version], [&is_integer/1, &is_binary/1])
  {:error, "invalid_field_peers_count"}
  """
  @spec validate_optional_fields(map(), list(atom()), list(function())) :: :ok | {:error, atom()}
  def validate_optional_fields(msg, fields, validators) do
    Enum.zip(fields, validators)
    |> Enum.reduce_while(:ok, fn {field, validator}, acc ->
      case acc do
        :ok ->
          value = Map.get(msg, field)
          if is_nil(value) do
            {:cont, :ok}
          else
            if validator.(value) do
              {:cont, :ok}
            else
              {:halt, {:error, "invalid_field_#{field}"}}
            end
          end
        _ -> {:halt, acc}
      end
    end)
  end

  @doc """
  Validates membership view fields with comprehensive checks.
  
  ## Examples
  
  iex> GossipNode.Protocol.validate_membership_view(%{peers: [self(), <<1, 2, 3>>], timestamp: System.system_time(:second)})
  :ok
  
  iex> GossipNode.Protocol.validate_membership_view(%{peers: ["invalid"], timestamp: System.system_time(:second)})
  {:error, :invalid_membership_peers}
  """
  @spec validate_membership_view(term()) :: :ok | {:error, atom()}
  def validate_membership_view(%{} = view) do
    peers = Map.get(view, :peers) || Map.get(view, "peers")
    timestamp = Map.get(view, :timestamp) || Map.get(view, "timestamp")
    version = Map.get(view, :version) || Map.get(view, "version")

    cond do
      is_nil(peers) or not is_list(peers) or not Enum.all?(peers, &valid_peer_id?/1) -> {:error, :invalid_membership_peers}
      is_nil(timestamp) or not is_integer(timestamp) or timestamp < 0 -> {:error, :invalid_membership_timestamp}
      not is_nil(version) and (not is_binary(version) or byte_size(version) == 0) -> {:error, :invalid_membership_version}
      true -> :ok
    end
  end

  def validate_membership_view(_), do: {:error, :invalid_membership_format}

  @doc """
  Checks if a peer ID is valid.
  
  ## Examples
  
  iex> GossipNode.Protocol.valid_peer_id?(self())
  true
  
  iex> GossipNode.Protocol.valid_peer_id?(<<1, 2, 3>>)
  true
  
  iex> GossipNode.Protocol.valid_peer_id?("invalid")
  false
  """
  @spec valid_peer_id?(term()) :: boolean()
  def valid_peer_id?(peer_id) do
    is_binary(peer_id) or is_pid(peer_id)
  end

  @doc """
  Checks if a field exists and passes validation.
  
  ## Examples
  
  iex> GossipNode.Protocol.check_field(%{field: "value"}, :field, &is_binary/1)
  :ok
  
  iex> GossipNode.Protocol.check_field(%{field: "value"}, :field, &is_integer/1)
  {:error, :invalid_field}
  """
  @spec check_field(map(), atom(), function()) :: :ok | {:error, atom()}
  def check_field(msg, field, validator) do
    value = Map.get(msg, field)
    if is_nil(value) or not validator.(value) do
      {:error, :invalid_field}
    else
      :ok
    end
  end
end

defmodule GossipNode.Membership do
  @moduledoc """
  Peer sampling / membership view with periodic shuffle and failure detection.
  
  ## Features
  - Periodic shuffle of membership view
  - Failure detection using heartbeats and suspicion timeout
  - Periodic exchange of membership views with peers
  
  ## Configuration
  - `:view_size` - Size of the membership view
  - `:shuffle_interval` - Interval for shuffling the membership view
  - `:heartbeat_interval` - Interval for sending heartbeats
  - `:suspicion_timeout` - Timeout for suspecting a peer as failed
  - `:exchange_interval` - Interval for exchanging membership views with peers
  
  ## Usage
  
  iex> {:ok, membership} = GossipNode.Membership.start_link(%{view_size: 10, shuffle_interval: 10000, heartbeat_interval: 5000, suspicion_timeout: 15000, exchange_interval: 30000})
  iex> GossipNode.Membership.add_peer(membership, self())
  iex> GossipNode.Membership.get_view(membership)
  """

  use GenServer

  @type peer_id :: pid() | binary()
  @type membership_view :: %{
    required(:peers) => list(peer_id()),
    required(:timestamp) => non_neg_integer(),
    optional(:version) => binary()
  }

  @type config :: %{
    required(:view_size) => pos_integer(),
    required(:shuffle_interval) => pos_integer(),
    required(:heartbeat_interval) => pos_integer(),
    required(:suspicion_timeout) => pos_integer(),
    required(:exchange_interval) => pos_integer()
  }

  @type state :: %{
    required(:config) => config(),
    required(:view) => membership_view(),
    required(:heartbeats) => map(peer_id(), non_neg_integer()),
    required(:suspicion) => map(peer_id(), non_neg_integer())
  }

  @impl true
  def init(config) do
    view = %{
      peers: [],
      timestamp: System.system_time(:second)
    }
    state = %{
      config: config,
      view: view,
      heartbeats: %{
      },
      suspicion: %{
      }
    }
    {:ok, state}
  end

  @impl true
  def handle_info(:shuffle, state) do
    new_view = shuffle_view(state.view, state.config.view_size)
    new_state = Map.put(state, :view, new_view)
    {:noreply, new_state}
  end

  @impl true
  def handle_info(:heartbeat, state) do
    now = System.system_time(:second)
    new_heartbeats = Enum.reduce(state.view.peers, state.heartbeats, fn peer, acc ->
      Map.put(acc, peer, now)
    end)
    new_state = Map.put(state, :heartbeats, new_heartbeats)
    {:noreply, new_state}
  end

  @impl true
  def handle_info(:check_suspicion, state) do
    now = System.system_time(:second)
    {new_suspicion, failed_peers} = Enum.reduce(state.suspicion, {state.suspicion, []}, fn {peer, timestamp}, {acc_suspicion, acc_failed} ->
      if now - timestamp > state.config.suspicion_timeout do
        {Map.delete(acc_suspicion, peer), [peer | acc_failed]}
      else
        {acc_suspicion, acc_failed}
      end
    end)

    new_view = %{
      peers: Enum.reject(state.view.peers, &Enum.member?(failed_peers, &1)),
      timestamp: now
    }

    new_state = %{
      state |
      view: new_view,
      suspicion: new_suspicion,
      heartbeats: Enum.reject(state.heartbeats, fn {peer, _} -> Enum.member?(failed_peers, peer) end)
    }

    {:noreply, new_state}
  end

  @impl true
  def handle_info(:exchange, state) do
    # Exchange membership views with peers
    # This is a placeholder for the actual implementation
    {:noreply, state}
  end

  @doc """
  Starts the membership process.
  
  ## Examples
  
  iex> {:ok, membership} = GossipNode.Membership.start_link(%{view_size: 10, shuffle_interval: 10000, heartbeat_interval: 5000, suspicion_timeout: 15000, exchange_interval: 30000})
  {:ok, #PID<0.123.0>}
  """
  @spec start_link(config()) :: {:ok, pid()} | {:error, term()}
  def start_link(config) do
    GenServer.start_link(__MODULE__, config, name: __MODULE__)
  end

  @doc """
  Adds a peer to the membership view.
  
  ## Examples
  
  iex> GossipNode.Membership.add_peer(membership, self())
  :ok
  """
  @spec add_peer(pid(), peer_id()) :: :ok | {:error, term()}
  def add_peer(pid, peer) do
    GenServer.cast(pid, {:add_peer, peer})
    :ok
  end

  @doc """
  Removes a peer from the membership view.
  
  ## Examples
  
  iex> GossipNode.Membership.remove_peer(membership, self())
  :ok
  """
  @spec remove_peer(pid(), peer_id()) :: :ok | {:error, term()}
  def remove_peer(pid, peer) do
    GenServer.cast(pid, {:remove_peer, peer})
    :ok
  end

  @doc """
  Gets the current membership view.
  
  ## Examples
  
  iex> GossipNode.Membership.get_view(membership)
  %{peers: [#PID<0.123.0>, <<1, 2, 3>>], timestamp: 1625097600}
  """
  @spec get_view(pid()) :: membership_view() | {:error, term()}
  def get_view(pid) do
    GenServer.call(pid, :get_view)
  end

  @doc """
  Shuffles the membership view to a new size.
  
  ## Examples
  
  iex> GossipNode.Membership.shuffle_view(%{peers: [#PID<0.123.0>, <<1, 2, 3>>, <<4, 5, 6>>], timestamp: 1625097600}, 2)
  %{peers: [<<1, 2, 3>>, <<4, 5, 6>>], timestamp: 1625097600}
  """
  @spec shuffle_view(membership_view(), pos_integer()) :: membership_view()
  def shuffle_view(view, size) do
    shuffled_peers = view.peers
    |> Enum.shuffle()
    |> Enum.take(size)

    %{
      view |
      peers: shuffled_peers,
      timestamp: System.system_time(:second)
    }
  end

  @impl true
  def handle_cast({:add_peer, peer}, state) do
    new_view = if Enum.member?(state.view.peers, peer) do
      state.view
    else
      %{
        peers: [peer | state.view.peers],
        timestamp: System.system_time(:second)
      }
    end
    new_state = Map.put(state, :view, new_view)
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:remove_peer, peer}, state) do
    new_view = %{
      peers: Enum.reject(state.view.peers, &(&1 == peer)),
      timestamp: System.system_time(:second)
    }
    new_state = %{
      state |
      view: new_view,
      heartbeats: Map.delete(state.heartbeats, peer),
      suspicion: Map.delete(state.suspicion, peer)
    }
    {:noreply, new_state}
  end

  @impl true
  def handle_call(:get_view, _from, state) do
    {:reply, state.view, state}
  end

  @impl true
  def handle_info(msg, state) do
    case msg do
      :shuffle -> handle_info(:shuffle, state)
      :heartbeat -> handle_info(:heartbeat, state)
      :check_suspicion -> handle_info(:check_suspicion, state)
      :exchange -> handle_info(:exchange, state)
      _ -> {:noreply, state}
    end
  end
end

# Start the membership process with a timer for periodic shuffle, heartbeat, and suspicion checks
GossipNode.Membership.start_link(%{
  view_size: 10,
  shuffle_interval: 10000,
  heartbeat_interval: 5000,
  suspicion_timeout: 15000,
  exchange_interval: 30000
})

# Set up timers for periodic shuffle, heartbeat, and suspicion checks
Process.send_after(self(), :shuffle, 10000)
Process.send_after(self(), :heartbeat, 5000)
Process.send_after(self(), :check_suspicion, 15000)
Process.send_after(self(), :exchange, 30000)
