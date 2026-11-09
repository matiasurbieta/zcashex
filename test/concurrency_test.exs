# Runs without a node: `mix test test/concurrency_test.exs`
defmodule ZcashexConcurrencyTest do
  use ExUnit.Case

  # Fake JSON-RPC node that takes 1s to answer each request.
  defp slow_node do
    {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(listen)
    spawn_link(fn -> accept(listen) end)
    port
  end

  defp accept(listen) do
    {:ok, sock} = :gen_tcp.accept(listen)
    spawn(fn ->
      {:ok, _request} = :gen_tcp.recv(sock, 0)
      Process.sleep(1000)
      body = ~s({"result":1,"error":null,"id":"zcashex"})
      :gen_tcp.send(sock, "HTTP/1.1 200 OK\r\ncontent-length: #{byte_size(body)}\r\nconnection: close\r\n\r\n#{body}")
      :gen_tcp.close(sock)
    end)
    accept(listen)
  end

  test "a slow call does not block the others" do
    start_supervised!(%{id: Zcashex, start: {Zcashex, :start_link, ["127.0.0.1", slow_node(), "u", "p"]}})

    {micros, results} =
      :timer.tc(fn ->
        1..3 |> Enum.map(fn _ -> Task.async(&Zcashex.getblockcount/0) end) |> Task.await_many()
      end)

    assert results == [{:ok, 1}, {:ok, 1}, {:ok, 1}]
    assert micros < 2_500_000, "calls were serialized: #{div(micros, 1000)}ms for 3 x 1s"
  end
end
