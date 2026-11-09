defmodule Zcashex.Client do
  @moduledoc """
  Client that communicates with the Zcash node.
  """
  use GenServer
  require Logger

  def init(state) do
    {:ok, state}
  end

  @doc """
  Calls a given Zcashd's JSON-RPC endpoint with params
  """
  # The request runs in its own process so one slow call (an address lookup can
  # take tens of seconds) does not queue every other caller behind it. hackney's
  # default pool (50 connections) still bounds how many reach the node at once.
  def handle_call({:call_endpoint, method, params}, from, state) do
    Task.start(fn -> GenServer.reply(from, request(method, params, state)) end)
    {:noreply, state}
  end

  @doc """
  Calls a given Zcashd's JSON-RPC endpoint with params
  """
  def handle_call({:call_endpoint, method}, from, state) do
    Zcashex.Client.handle_call({:call_endpoint, method, []}, from, state)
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
      {:ok, %HTTPoison.Response{body: body}} ->
        case Poison.decode(body) do
          {:ok, %{"error" => nil, "result" => result}} ->
            {:ok, result}

          {:ok, %{"error" => %{"message" => message}}} ->
            {:error, message}

          _ ->
            {:error, "Unknown error."}
        end

      _ ->
        {:error, "Unknown error."}
    end
  end
end
