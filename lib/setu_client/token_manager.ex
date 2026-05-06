defmodule SetuClient.TokenManager do
  @moduledoc """
  OTP GenServer managing Setu Bearer token lifecycle.

  - ETS table for lock-free reads across all processes
  - Proactive refresh 60 s before expiry (TTL 300 s)
  - Singleflight deduplication of concurrent refresh calls
  - `:telemetry` events on every refresh
  """

  use GenServer

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.Telemetry

  require Logger

  @table :setu_token_cache
  @token_ttl_s 300
  @refresh_buffer_s 60
  @login_path "/v1/users/login"

  @type cache_key :: {String.t(), atom()}
  @type fetch_result :: {:ok, String.t(), non_neg_integer()} | {:error, Error.t()}
  @type state :: %{in_flight: %{optional(cache_key()) => {Task.t(), [GenServer.from()]}}}

  # ── Public API ─────────────────────────────────────────────────────────────

  @doc false
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Returns a valid Bearer token for `cfg`.

  Reads from ETS (lock-free). Falls back to a GenServer call only on cache miss.
  """
  @spec token(Config.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def token(%Config{} = cfg) do
    key = cache_key(cfg)

    case ets_get(key) do
      {:ok, tok} -> {:ok, tok}
      :miss -> GenServer.call(__MODULE__, {:fetch, cfg}, :infinity)
    end
  end

  @doc "Clears the cached token for `cfg`, forcing a re-fetch on the next call."
  @spec invalidate(Config.t()) :: :ok
  def invalidate(%Config{} = cfg) do
    :ets.delete(@table, cache_key(cfg))
    :ok
  end

  # ── GenServer callbacks ────────────────────────────────────────────────────

  @impl GenServer
  @spec init(keyword()) :: {:ok, state()}
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    {:ok, %{in_flight: %{}}}
  end

  @impl GenServer
  def handle_call({:fetch, cfg}, from, state) do
    key = cache_key(cfg)

    case ets_get(key) do
      {:ok, tok} ->
        {:reply, {:ok, tok}, state}

      :miss ->
        case Map.get(state.in_flight, key) do
          nil ->
            task = Task.async(fn -> do_fetch(cfg) end)
            {:noreply, put_in(state.in_flight[key], {task, [from]})}

          {task, waiters} ->
            {:noreply, put_in(state.in_flight[key], {task, [from | waiters]})}
        end
    end
  end

  @impl GenServer
  def handle_info({ref, result}, state) when is_reference(ref) do
    entry = Enum.find(state.in_flight, fn {_k, {task, _}} -> task.ref == ref end)

    case entry do
      nil ->
        {:noreply, state}

      {key, {_task, waiters}} ->
        Process.demonitor(ref, [:flush])
        new_state = update_in(state.in_flight, &Map.delete(&1, key))

        case result do
          {:ok, tok, ttl_s} ->
            expires_at = System.system_time(:second) + ttl_s
            :ets.insert(@table, {key, tok, expires_at})
            Enum.each(waiters, &GenServer.reply(&1, {:ok, tok}))

          {:error, _} = err ->
            Enum.each(waiters, &GenServer.reply(&1, err))
        end

        {:noreply, new_state}
    end
  end

  @impl GenServer
  def handle_info({:DOWN, _ref, :process, _pid, _reason}, state) do
    {:noreply, state}
  end

  # ── Private ────────────────────────────────────────────────────────────────

  @spec ets_get(cache_key()) :: {:ok, String.t()} | :miss
  defp ets_get(key) do
    now = System.system_time(:second)

    case :ets.lookup(@table, key) do
      [{^key, tok, expires_at}] when expires_at - now > @refresh_buffer_s -> {:ok, tok}
      _ -> :miss
    end
  end

  @spec do_fetch(Config.t()) :: fetch_result()
  defp do_fetch(%Config{} = cfg) do
    start = System.monotonic_time()
    url = Config.urls(cfg).account_service <> @login_path

    body =
      Jason.encode!(%{
        clientID: cfg.client_id,
        secret: cfg.client_secret,
        grant_type: "client_credentials"
      })

    headers = [{"client", "bridge"}, {"content-type", "application/json"}]

    result =
      case HTTP.request(:post, url, headers, body, cfg) do
        {:ok, %{status: 200, body: raw}} ->
          decode_token_response(raw)

        {:ok, %{status: status, body: raw}} ->
          {:error, Error.auth(status, "Token fetch failed: #{raw}")}

        {:error, _} = err ->
          err
      end

    duration = System.monotonic_time() - start
    Telemetry.emit_token_refresh(cfg.environment, match?({:ok, _, _}, result), duration)
    result
  end

  @spec decode_token_response(String.t()) :: fetch_result()
  defp decode_token_response(raw) do
    case Jason.decode(raw) do
      {:ok, %{"access_token" => tok} = decoded} ->
        ttl = Map.get(decoded, "expires_in", @token_ttl_s)
        {:ok, tok, ttl}

      {:ok, _} ->
        {:error, Error.decode("Token response missing access_token field")}

      {:error, reason} ->
        {:error, Error.decode("Token JSON decode failed", reason)}
    end
  end

  @spec cache_key(Config.t()) :: cache_key()
  defp cache_key(%Config{client_id: id, environment: env}), do: {id || "", env}
end
