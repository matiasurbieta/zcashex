# Runs without a node: `mix test test/concurrency_test.exs`
defmodule ZcashexConcurrencyTest do
  use ExUnit.Case

  # Fake JSON-RPC node. `delay` is how long it takes to answer; :never means it
  # reads the request and then sits on the socket, telling `notify` when the
  # client hangs up.
  defp fake_node(delay, notify \\ nil) do
    {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(listen)
    spawn_link(fn -> accept(listen, delay, notify) end)
    port
  end

  defp accept(listen, delay, notify) do
    {:ok, sock} = :gen_tcp.accept(listen)

    pid =
      spawn(fn ->
        {:ok, _request} = :gen_tcp.recv(sock, 0)
        answer(sock, delay, notify)
      end)

    :gen_tcp.controlling_process(sock, pid)
    accept(listen, delay, notify)
  end

  defp answer(sock, :never, notify) do
    {:error, :closed} = :gen_tcp.recv(sock, 0)
    if notify, do: send(notify, :client_hung_up)
  end

  defp answer(sock, delay, _notify) do
    Process.sleep(delay)
    body = ~s({"result":1,"error":null,"id":"zcashex"})

    :gen_tcp.send(
      sock,
      "HTTP/1.1 200 OK\r\ncontent-length: #{byte_size(body)}\r\nconnection: close\r\n\r\n#{body}"
    )

    :gen_tcp.close(sock)
  end

  defp start_client(port) do
    start_supervised!(%{
      id: Zcashex,
      start: {Zcashex, :start_link, ["127.0.0.1", port, "u", "p"]}
    })
  end

  test "a slow call does not block the others" do
    start_client(fake_node(1000))

    {micros, results} =
      :timer.tc(fn ->
        1..3 |> Enum.map(fn _ -> Task.async(&Zcashex.getblockcount/0) end) |> Task.await_many()
      end)

    assert results == [{:ok, 1}, {:ok, 1}, {:ok, 1}]
    assert micros < 2_500_000, "calls were serialized: #{div(micros, 1000)}ms for 3 x 1s"
  end

  test "a node that never answers gives an error after the call's timeout, not an exit" do
    start_client(fake_node(:never))

    {micros, result} = :timer.tc(fn -> Zcashex.Client.call("getblockcount", [], 300) end)

    assert {:error, _} = result
    assert micros < 1_500_000, "waited #{div(micros, 1000)}ms for a 300ms timeout"
  end

  test "a refused connection fails at once" do
    {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false])
    {:ok, port} = :inet.port(listen)
    :gen_tcp.close(listen)
    start_client(port)

    {micros, result} = :timer.tc(&Zcashex.getblockcount/0)

    assert {:error, _} = result
    assert micros < 2_500_000
  end

  # The bug this guards: the request used to run in an unlinked Task, so a caller
  # that timed out left the node working on it for up to 120s.
  test "a caller that gives up takes its request with it" do
    start_client(fake_node(:never, self()))

    task = Task.async(fn -> Zcashex.getblock(1, 2) end)
    Process.sleep(200)
    Task.shutdown(task, :brutal_kill)

    assert_receive :client_hung_up, 2_000
  end

  test "a full URL in the host is used as is" do
    port = fake_node(0)

    start_supervised!(%{
      id: Zcashex,
      start: {Zcashex, :start_link, ["http://127.0.0.1:#{port}", 1, "u", "p"]}
    })

    assert Zcashex.getblockcount() == {:ok, 1}
  end

  test "each call reports its method and time, and whether the node was reached" do
    start_client(fake_node(0))
    parent = self()

    :telemetry.attach(
      "t",
      [:zcashex, :call, :stop],
      fn _, m, meta, _ -> send(parent, {m, meta}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach("t") end)

    assert Zcashex.getblockcount() == {:ok, 1}
    assert_receive {%{duration: d}, %{method: "getblockcount", transport_error: nil}} when d > 0
  end
end
