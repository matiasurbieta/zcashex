defmodule Zcashex.CacheTest do
  use ExUnit.Case, async: true

  setup do
    Zcashex.Cache.ensure_started()
    :ok
  end

  test "misses on a key that was never stored" do
    assert Zcashex.Cache.fetch({"__cache_test_miss__", []}) == :miss
  end

  test "returns a stored value that never expires" do
    key = {"__cache_test_forever__", ["a"]}
    Zcashex.Cache.put(key, {:ok, %{"x" => 1}}, :infinity)

    assert Zcashex.Cache.fetch(key) == {:ok, {:ok, %{"x" => 1}}}
  end

  test "expires entries once their ttl elapses" do
    key = {"__cache_test_ttl__", ["b"]}
    Zcashex.Cache.put(key, {:ok, %{"x" => 2}}, 10)

    assert Zcashex.Cache.fetch(key) == {:ok, {:ok, %{"x" => 2}}}
    Process.sleep(20)
    assert Zcashex.Cache.fetch(key) == :miss
  end

  test "ensure_started/0 is safe to call more than once" do
    assert Zcashex.Cache.ensure_started() == :ok
    assert Zcashex.Cache.ensure_started() == :ok
  end
end
