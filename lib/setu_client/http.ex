defmodule SetuClient.HTTP do
  @moduledoc """
  Shared HTTP client used by all Setu SDK sub-modules.

  Layers over `Finch` with rate limiting, full-jitter exponential backoff,
  structured `SetuClient.Error` decoding, and `:telemetry` spans.
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.RateLimiter
  alias SetuClient.Telemetry

  require Logger

  @user_agent "setu-elixir/1.0.0"

  @type raw_response :: %{
          status: non_neg_integer(),
          headers: [{String.t(), String.t()}],
          body: String.t()
        }

  # ── Public API ─────────────────────────────────────────────────────────────

  @doc """
  Executes an HTTP request with retry and rate limiting.

  Returns `{:ok, raw_response()}` or `{:error, %SetuClient.Error{}}`.
  """
  @spec request(atom(), String.t(), [{String.t(), String.t()}], String.t() | nil, Config.t()) ::
          {:ok, raw_response()} | {:error, Error.t()}
  def request(method, url, extra_headers, body, %Config{} = cfg) do
    headers = [{"user-agent", @user_agent} | extra_headers]
    do_request(method, url, headers, body, cfg, 0)
  end

  @doc """
  Executes a JSON API request and decodes a 2xx response into a map.

  Returns `{:ok, map()}` or `{:error, %SetuClient.Error{}}`.
  """
  @spec json_request(
          atom(),
          String.t(),
          [{String.t(), String.t()}],
          map() | nil,
          Config.t()
        ) :: {:ok, map()} | {:error, Error.t()}
  def json_request(method, url, extra_headers, body, %Config{} = cfg) do
    encoded = if body, do: Jason.encode!(body), else: ""

    all_headers =
      [{"content-type", "application/json"}, {"accept", "application/json"} | extra_headers]

    case request(method, url, all_headers, encoded, cfg) do
      {:ok, %{status: status, body: raw}} when status in 200..299 ->
        decode_body(raw)

      {:ok, %{status: status, headers: resp_headers, body: raw}} ->
        {:error, decode_error(status, resp_headers, raw)}

      {:error, _} = err ->
        err
    end
  end

  # ── Private ────────────────────────────────────────────────────────────────

  @spec do_request(
          atom(),
          String.t(),
          [{String.t(), String.t()}],
          String.t() | nil,
          Config.t(),
          non_neg_integer()
        ) :: {:ok, raw_response()} | {:error, Error.t()}
  defp do_request(method, url, headers, body, %Config{} = cfg, attempt) do
    case RateLimiter.acquire(cfg) do
      {:error, :timeout} ->
        {:error, Error.network("Rate-limit wait timed out")}

      :ok ->
        meta = %{method: method, url: url, attempt: attempt}

        result =
          Telemetry.span([:setu, :request], meta, fn ->
            finch_request(method, url, headers, body, cfg)
          end)

        decide_retry(result, method, url, headers, body, cfg, attempt)
    end
  end

  @spec decide_retry(
          {:ok, raw_response()} | {:error, Error.t()},
          atom(),
          String.t(),
          [{String.t(), String.t()}],
          String.t() | nil,
          Config.t(),
          non_neg_integer()
        ) :: {:ok, raw_response()} | {:error, Error.t()}
  defp decide_retry(result, method, url, headers, body, cfg, attempt) do
    cond do
      success?(result) ->
        result

      attempt >= cfg.max_retries ->
        result

      retryable?(result) ->
        Process.sleep(backoff_ms(attempt, cfg))
        do_request(method, url, headers, body, cfg, attempt + 1)

      true ->
        result
    end
  end

  @spec success?({:ok, raw_response()} | {:error, Error.t()}) :: boolean()
  defp success?({:ok, %{status: status}}) when status in 200..299, do: true
  defp success?(_), do: false

  @spec retryable?({:ok, raw_response()} | {:error, Error.t()}) :: boolean()
  defp retryable?({:ok, %{status: s}}) when s in [429, 500, 502, 503, 504], do: true
  defp retryable?({:error, %Error{retryable: true}}), do: true
  defp retryable?(_), do: false

  @spec finch_request(
          atom(),
          String.t(),
          [{String.t(), String.t()}],
          String.t() | nil,
          Config.t()
        ) :: {:ok, raw_response()} | {:error, Error.t()}
  defp finch_request(method, url, headers, body, %Config{} = cfg) do
    req = Finch.build(method, url, headers, body || "")

    case Finch.request(req, SetuClient.Finch, receive_timeout: cfg.timeout) do
      {:ok, %Finch.Response{status: status, headers: resp_headers, body: resp_body}} ->
        {:ok, %{status: status, headers: resp_headers, body: resp_body}}

      {:error, %Mint.TransportError{reason: reason}} ->
        {:error, Error.network("Transport error", reason)}

      {:error, %Mint.HTTPError{reason: reason}} ->
        {:error, Error.network("HTTP error", reason)}

      {:error, reason} ->
        {:error, Error.network("Request failed", reason)}
    end
  end

  @spec decode_body(String.t()) :: {:ok, map()} | {:error, Error.t()}
  defp decode_body(""), do: {:ok, %{}}

  defp decode_body(raw) do
    case Jason.decode(raw) do
      {:ok, decoded} -> {:ok, decoded}
      {:error, reason} -> {:error, Error.decode("JSON decode failed", reason)}
    end
  end

  @spec decode_error(non_neg_integer(), [{String.t(), String.t()}], String.t()) :: Error.t()
  defp decode_error(status, headers, raw) do
    trace_id = header_value(headers, "x-trace-id")
    retry_after = header_value(headers, "retry-after")

    {code, message} =
      case Jason.decode(raw) do
        {:ok, %{"code" => c, "message" => m}} -> {c, m}
        {:ok, %{"error" => c, "message" => m}} -> {c, m}
        {:ok, %{"message" => m}} -> {Integer.to_string(status), m}
        _ -> {Integer.to_string(status), raw}
      end

    case status do
      s when s in [401, 403] -> Error.auth(s, message, trace_id)
      429 -> Error.rate_limit(trace_id, retry_after)
      _ -> Error.api(status, code, message, trace_id)
    end
  end

  @spec header_value([{String.t(), String.t()}], String.t()) :: String.t() | nil
  defp header_value(headers, name) do
    case List.keyfind(headers, name, 0) do
      {_, value} -> value
      nil -> nil
    end
  end

  # Full-jitter backoff: sleep in [0, min(max_delay, base * 2^attempt)]
  @spec backoff_ms(non_neg_integer(), Config.t()) :: pos_integer()
  defp backoff_ms(attempt, %Config{retry_base_delay: base, retry_max_delay: max_d}) do
    cap = min(max_d, round(base * :math.pow(2, attempt)))
    :rand.uniform(max(1, cap))
  end
end
