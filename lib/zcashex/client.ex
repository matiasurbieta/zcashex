defmodule Zcashex.Client do
  @moduledoc """
  Client that communicates with the Zcash node.
  """
  use GenServer
  require Logger

  # Methods whose result depends only on their input, never on chain state -
  # safe to cache forever.
  @cache_forever ~w(decoderawtransaction validateaddress z_validateaddress z_listunifiedreceivers)

  # Methods keyed by an immutable id (block hash / txid) but whose response
  # includes a time-varying "confirmations" count - cached briefly so bursts
  # of duplicate lookups don't all hit the node, without serving stale data
  # for long.
  @cache_briefly ~w(getblock getrawtransaction getblockheader)
  @brief_ttl_ms 60_000

  def init(state) do
    Zcashex.Cache.ensure_started()
    {:ok, state}
  end

  @doc """
  Calls a given Zcashd's JSON-RPC endpoint with params
  """
  def handle_call({:call_endpoint, method, params}, from, state) do
    key = {method, params}

    case Zcashex.Cache.fetch(key) do
      {:ok, cached} ->
        {:reply, cached, state}

      :miss ->
        # Perform the HTTP request in an unlinked task so a slow or hung
        # request doesn't block the GenServer's mailbox and serialize every
        # other concurrent call behind it. `from` lets us reply once the
        # task finishes, out of band.
        Task.start(fn ->
          result = request(method, params, state)

          case cache_ttl(method) do
            nil -> :ok
            ttl -> if match?({:ok, _}, result), do: Zcashex.Cache.put(key, result, ttl)
          end

          GenServer.reply(from, result)
        end)

        {:noreply, state}
    end
  end

  def handle_call({:call_endpoint, method}, from, state) do
    handle_call({:call_endpoint, method, []}, from, state)
  end

  defp cache_ttl(method) do
    cond do
      method in @cache_forever -> :infinity
      method in @cache_briefly -> @brief_ttl_ms
      true -> nil
    end
  end

  defp request(method, params, state) do
    response =
      HTTPoison.post(
        "http://#{state.host}:#{state.port}",
        Poison.encode!(%{
          "jsonrpc" => "1.0",
          "id" => "zcashex",
          "method" => method,
          "params" => params
        }),
        [{"Content-Type", "text/plain"}],
        hackney: [basic_auth: {state.username, state.password}],
        recv_timeout: 120_000
      )

    case response do
      {:ok, %HTTPoison.Response{status_code: 200, body: body}} ->
        {:ok, %{"error" => nil, "id" => "zcashex", "result" => result}} = Poison.decode(body)
        {:ok, result}

      {:ok, %HTTPoison.Response{body: body}} ->
        case Poison.decode(body) do
          {:ok, %{"error" => %{"message" => message}, "id" => "zcashex", "result" => nil}} ->
            {:error, message}

          _ ->
            {:error, "Unknown error."}
        end

      _ ->
        {:error, "Unknown error."}
    end
  end
end
