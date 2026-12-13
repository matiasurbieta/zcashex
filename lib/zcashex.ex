defmodule Zcashex do
  @moduledoc """
  Documentation for `Zcashex`.

  Every call returns `{:ok, result}` or `{:error, reason}` and runs in the
  caller's process (see `Zcashex.Client`). Timeouts are per method: short for
  cheap node info, longer for block and transaction lookups, longest for the
  address index and broadcasts, which can legitimately take seconds.
  """
  alias Zcashex.Client

  @info 5_000
  @lookup 10_000
  @address 30_000
  @submit 30_000

  @spec start_link(String.t(), String.t() | non_neg_integer(), String.t(), String.t()) ::
          :ignore | {:error, any} | {:ok, pid}
  def start_link(host, port, username, password) do
    Client.start_link(%{host: host, port: port, username: username, password: password})
  end

  @info_methods ~w(getblockchaininfo
                   getmempoolinfo
                   gettxoutsetinfo
                   getinfo
                   getmemoryinfo
                   getmininginfo
                   getnetworkinfo
                   getpeerinfo
                   getbestblockhash
                   getblockcount
                   getdifficulty
                   )a
  Enum.each(@info_methods, fn method ->
    @doc """
    https://zcash-rpc.github.io/#{method}.html
    """
    def unquote(method)() do
      Client.call(unquote(Atom.to_string(method)), [], @info)
    end
  end)

  def getblock(hash, verbosity)
      when is_binary(hash) and is_integer(verbosity) and verbosity in 0..2 do
    Client.call("getblock", [hash, verbosity], @lookup)
  end

  def getblock(height, verbosity)
      when is_integer(height) and is_integer(verbosity) and verbosity in 0..2 do
    Client.call("getblock", [Integer.to_string(height), verbosity], @lookup)
  end

  def getblocksubsidy() do
    Client.call("getblocksubsidy", [], @info)
  end

  def getblocksubsidy(height) when is_integer(height) do
    Client.call("getblocksubsidy", [height], @info)
  end

  @doc """
  https://zcash-rpc.github.io/getnetworksolps.html
  """
  def getnetworksolps(blocks \\ 120, height \\ -1) do
    Client.call("getnetworksolps", [blocks, height], @info)
  end

  def getblockhashes(high, low, no_orphans \\ true, logical_times \\ true)
      when is_integer(high) and is_integer(low) and is_boolean(no_orphans) and
             is_boolean(logical_times) do
    Client.call(
      "getblockhashes",
      [high, low, %{"noOrphans" => no_orphans, "logicalTimes" => logical_times}],
      @lookup
    )
  end

  @doc """
  https://zcash-rpc.github.io/getrawtransaction.html
  """
  def getrawtransaction(transaction_id, verbosity \\ 1)
      when is_integer(verbosity) and verbosity >= 0 do
    Client.call("getrawtransaction", [transaction_id, verbosity], @lookup)
  end

  @doc """
  https://zcash-rpc.github.io/sendrawtransaction.html
  """
  def sendrawtransaction(hex) do
    Client.call("sendrawtransaction", [hex], @submit)
  end

  @doc """
  https://github.com/zcash/zcash/blob/master/doc/payment-disclosure.md
  """
  def z_validatepaymentdisclosure(hex) do
    Client.call("z_validatepaymentdisclosure", [hex], @submit)
  end

  @doc """
  https://zcash-rpc.github.io/getaddressbalance.html
  """
  def getaddressbalance(taddr) when is_binary(taddr) do
    Client.call("getaddressbalance", [%{"addresses" => [taddr]}], @address)
  end

  def getaddressbalance(taddr) when is_list(taddr) do
    Client.call("getaddressbalance", [%{"addresses" => taddr}], @address)
  end

  @doc """
  https://zcash-rpc.github.io/getaddressdeltas.html
  """
  def getaddressdeltas(taddr, start_block \\ nil, end_block \\ nil, chaininfo \\ true) do
    Client.call(
      "getaddressdeltas",
      [
        %{
          "addresses" => [taddr],
          "start" => start_block,
          "end" => end_block,
          "chainInfo" => chaininfo
        }
      ],
      @address
    )
  end

  @doc """
  https://zcash-rpc.github.io/getaddresstxids.html
  """
  def getaddresstxids(taddr, start_block \\ nil, end_block \\ nil) do
    Client.call(
      "getaddresstxids",
      [%{"addresses" => [taddr], "start" => start_block, "end" => end_block}],
      @address
    )
  end

  @doc """
  https://zcash-rpc.github.io/decoderawtransaction.html
  """
  def decoderawtransaction(hexstring) do
    Client.call("decoderawtransaction", [hexstring], @lookup)
  end

  @doc """
  https://zcash-rpc.github.io/validateaddress.html
  """
  def validateaddress(address) do
    Client.call("validateaddress", [address], @info)
  end

  @doc """
  https://zcash-rpc.github.io/z_validateaddress.html
  """
  def z_validateaddress(address) do
    Client.call("z_validateaddress", [address], @info)
  end

  @doc """
  https://zcash-rpc.github.io/getblockheader.html
  """
  def getblockheader(hash) do
    Client.call("getblockheader", [hash], @lookup)
  end

  @doc """
  https://zcash-rpc.github.io/getrawmempool.html
  """
  def getrawmempool(verbose) do
    Client.call("getrawmempool", [verbose], @lookup)
  end

  @doc """
  Note: this function can only be used on the regtest network
  https://zcash-rpc.github.io/generate.html
  """
  def generate(count) do
    Client.call("generate", [count], 120_000)
  end

  @doc """
  https://zcash.github.io/rpc/z_listunifiedreceivers.html
  """
  def z_listunifiedreceivers(unified_address) do
    Client.call("z_listunifiedreceivers", [unified_address], @info)
  end
end
