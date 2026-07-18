defmodule Zcashex.Cache do
  @moduledoc """
  ETS-backed cache for JSON-RPC responses, keyed by `{method, params}`.

  Only responses for methods known to be pure or effectively immutable are
  ever stored - see `Zcashex.Client`'s cache policy. Callers should not need
  to use this module directly.
  """

  use GenServer

  @table :zcashex_cache

  @doc """
  Ensures the cache's backing ETS table exists, starting its dedicated owner
  process if this is the first call. The table's lifetime must not be tied to
  whichever caller happens to create it - that process can be short-lived (a
  request handler, a test) and its exit would delete the table out from under
  every other reader. `start` (not `start_link`) is deliberate: linking would
  tie the owner's lifetime back to the caller anyway.
  """
  def ensure_started do
    case GenServer.start(__MODULE__, :ok, name: __MODULE__) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end
  end

  @doc "Looks up `key`, returning `{:ok, value}` on a live entry or `:miss` otherwise."
  def fetch(key) do
    case :ets.lookup(@table, key) do
      [{^key, value, :infinity}] ->
        {:ok, value}

      [{^key, value, expires_at}] ->
        if System.monotonic_time(:millisecond) < expires_at do
          {:ok, value}
        else
          :ets.delete(@table, key)
          :miss
        end

      [] ->
        :miss
    end
  end

  @doc "Stores `value` under `key`. `ttl_ms` is `:infinity` or a millisecond lifetime."
  def put(key, value, ttl_ms) do
    expires_at =
      case ttl_ms do
        :infinity -> :infinity
        ms -> System.monotonic_time(:millisecond) + ms
      end

    :ets.insert(@table, {key, value, expires_at})
    value
  end

  @impl GenServer
  def init(:ok) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    {:ok, %{}}
  end
end
