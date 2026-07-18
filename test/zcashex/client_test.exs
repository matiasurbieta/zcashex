defmodule Zcashex.ClientTest do
  use ExUnit.Case, async: true

  @moduledoc """
  Exercises Zcashex.Client's concurrency and caching behavior against a
  minimal fake JSON-RPC server, so these run without a live zcashd/zebra node.
  """

  @server_delay_ms 150

  setup do
    {:ok, listener} =
      :gen_tcp.listen(0, [:binary, packet: :raw, active: false, reuseaddr: true])

    {:ok, port} = :inet.port(listener)
    hits = :counters.new(1, [])

    server_pid = spawn_link(fn -> accept_loop(listener, hits) end)

    {:ok, client} =
      GenServer.start_link(Zcashex.Client, %{
        host: "127.0.0.1",
        port: port,
        username: "user",
        password: "pass"
      })

    on_exit(fn ->
      Process.exit(server_pid, :kill)
      :gen_tcp.close(listener)
    end)

    %{client: client, hits: hits}
  end

  test "concurrent calls run in parallel instead of queueing through the client", %{
    client: client
  } do
    {time_us, results} =
      :timer.tc(fn ->
        1..5
        |> Enum.map(fn i ->
          Task.async(fn -> GenServer.call(client, {:call_endpoint, "getinfo", [i]}, 2000) end)
        end)
        |> Enum.map(&Task.await(&1, 2000))
      end)

    assert Enum.all?(results, &match?({:ok, _}, &1))
    # Serialized (old behavior), 5 calls at @server_delay_ms each would take
    # >= 750ms. Running concurrently should stay close to a single round trip.
    assert time_us / 1000 < 3 * @server_delay_ms
  end

  test "repeated calls to a cached method only hit the server once", %{
    client: client,
    hits: hits
  } do
    params = ["__client_test_cache_hash__", 1]

    assert {:ok, first} = GenServer.call(client, {:call_endpoint, "getblock", params}, 2000)
    assert :counters.get(hits, 1) == 1

    {time_us, {:ok, second}} =
      :timer.tc(fn -> GenServer.call(client, {:call_endpoint, "getblock", params}, 2000) end)

    assert second == first
    assert :counters.get(hits, 1) == 1
    # A cache hit replies immediately, without waiting on the fake server's delay.
    assert time_us / 1000 < @server_delay_ms
  end

  test "repeated calls to a non-cacheable method hit the server every time", %{
    client: client,
    hits: hits
  } do
    assert {:ok, _} = GenServer.call(client, {:call_endpoint, "getinfo", []}, 2000)
    assert {:ok, _} = GenServer.call(client, {:call_endpoint, "getinfo", []}, 2000)

    assert :counters.get(hits, 1) == 2
  end

  defp accept_loop(listener, hits) do
    case :gen_tcp.accept(listener, 500) do
      {:ok, socket} ->
        :counters.add(hits, 1, 1)
        Task.start(fn -> respond(socket) end)
        accept_loop(listener, hits)

      {:error, :timeout} ->
        accept_loop(listener, hits)

      {:error, :closed} ->
        :ok
    end
  end

  defp respond(socket) do
    Process.sleep(@server_delay_ms)

    body =
      Poison.encode!(%{"jsonrpc" => "1.0", "id" => "zcashex", "error" => nil, "result" => %{}})

    response =
      "HTTP/1.1 200 OK\r\n" <>
        "Content-Type: application/json\r\n" <>
        "Content-Length: #{byte_size(body)}\r\n" <>
        "Connection: close\r\n\r\n" <>
        body

    :gen_tcp.send(socket, response)
    :gen_tcp.close(socket)
  end
end
