defmodule Zcashex.Client do
  @moduledoc """
  Sends JSON-RPC requests to the node.

  Requests run in the calling process. A caller that gives up (a timed-out Task,
  a killed request) takes its HTTP request with it and hackney frees the
  connection; when requests ran in an unlinked Task behind a GenServer, the node
  kept working for up to 120s after nobody was waiting. hackney's default pool
  (50 connections) still bounds how many reach the node at once.

  The process started by `start_link/1` only publishes the endpoint config.
  """
  use GenServer

  @connect_timeout 2_000

  def start_link(config), do: GenServer.start_link(__MODULE__, config, name: Zcashex)

  @impl true
  def init(config) do
    :persistent_term.put(__MODULE__, config)
    {:ok, config}
  end

  @doc """
  Calls `method` with `params`, waiting at most `timeout` ms for the node to
  answer. Returns `{:ok, result}` or `{:error, reason}`; it never exits.
  """
  def call(method, params \\ [], timeout \\ 5_000) do
    config = :persistent_term.get(__MODULE__)

    body =
      Poison.encode!(%{
        "jsonrpc" => "1.0",
        "id" => "zcashex",
        "method" => method,
        "params" => params
      })

    # [:zcashex, :call, :start | :stop] with the method only, never the params:
    # `transport_error` is set when the node was not reached or did not answer.
    :telemetry.span([:zcashex, :call], %{method: method}, fn ->
      case HTTPoison.post(url(config), body, [{"Content-Type", "text/plain"}],
             hackney: [basic_auth: {config.username, config.password}],
             timeout: @connect_timeout,
             recv_timeout: timeout
           ) do
        {:ok, %HTTPoison.Response{body: body}} ->
          {decode(body), %{method: method, transport_error: nil}}

        {:error, %HTTPoison.Error{reason: reason}} ->
          message = error_message(reason)
          {{:error, message}, %{method: method, transport_error: message}}
      end
    end)
  end

  # A host given as a full URL (to reach an https endpoint) is used as is.
  defp url(%{host: host, port: port}) do
    if String.starts_with?(host, ["http://", "https://"]),
      do: host,
      else: "http://#{host}:#{port}"
  end

  defp decode(body) do
    case Poison.decode(body) do
      {:ok, %{"error" => nil, "result" => result}} -> {:ok, result}
      {:ok, %{"error" => %{"message" => message}}} -> {:error, message}
      _ -> {:error, "Unknown error."}
    end
  end

  defp error_message(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp error_message(reason), do: inspect(reason)
end
