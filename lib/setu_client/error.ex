defmodule SetuClient.Error do
  @moduledoc """
  Structured error returned by every Setu SDK function.

  All public functions return `{:ok, result}` or `{:error, %SetuClient.Error{}}`.

  ## Error types

  | `type`        | Meaning                                          |
  |---------------|--------------------------------------------------|
  | `:api`        | Setu returned a structured HTTP error response   |
  | `:auth`       | HTTP 401 / 403 — bad or expired credentials      |
  | `:rate_limit` | HTTP 429 — slow down; `retry_after` may be set   |
  | `:network`    | TCP / DNS / TLS failure; always retryable         |
  | `:validation` | Client-side check failed; no HTTP call was made  |
  | `:decode`     | Response body could not be decoded               |

  ## Pattern matching

      case SetuClient.Payments.UPI.create_dqr(cfg, merchant_id, params) do
        {:ok, qr} ->
          qr["intentLink"]

        {:error, %SetuClient.Error{type: :validation, field: f, message: m}} ->
          Logger.error("bad field \#{f}: \#{m}")

        {:error, %SetuClient.Error{type: :rate_limit, retry_after: ra}} ->
          backoff(ra)

        {:error, err} ->
          Logger.error(SetuClient.Error.message(err))
      end
  """

  @type error_type :: :api | :auth | :rate_limit | :network | :validation | :decode

  @type t :: %__MODULE__{
          type: error_type(),
          http_status: non_neg_integer() | nil,
          code: String.t() | nil,
          message: String.t(),
          field: String.t() | nil,
          trace_id: String.t() | nil,
          retry_after: String.t() | nil,
          retryable: boolean(),
          cause: term()
        }

  defstruct [
    :type,
    :http_status,
    :code,
    :message,
    :field,
    :trace_id,
    :retry_after,
    :cause,
    retryable: false
  ]

  @doc "Builds an `:api` error from a non-2xx HTTP response."
  @spec api(non_neg_integer(), String.t(), String.t(), String.t() | nil) :: t()
  def api(status, code, message, trace_id \\ nil) do
    %__MODULE__{
      type: :api,
      http_status: status,
      code: code,
      message: message,
      trace_id: trace_id,
      retryable: status in [429, 500, 502, 503, 504]
    }
  end

  @doc "Builds an `:auth` error for HTTP 401 / 403."
  @spec auth(non_neg_integer(), String.t(), String.t() | nil) :: t()
  def auth(status, message, trace_id \\ nil) do
    %__MODULE__{
      type: :auth,
      http_status: status,
      code: "AUTH_ERROR",
      message: message,
      trace_id: trace_id,
      retryable: false
    }
  end

  @doc "Builds a `:rate_limit` error for HTTP 429."
  @spec rate_limit(String.t() | nil, String.t() | nil) :: t()
  def rate_limit(trace_id \\ nil, retry_after \\ nil) do
    %__MODULE__{
      type: :rate_limit,
      http_status: 429,
      code: "RATE_LIMIT_EXCEEDED",
      message: "Rate limit exceeded",
      trace_id: trace_id,
      retry_after: retry_after,
      retryable: true
    }
  end

  @doc "Builds a `:network` error from a transport-level exception."
  @spec network(String.t(), term()) :: t()
  def network(message, cause \\ nil) do
    %__MODULE__{
      type: :network,
      code: "NETWORK_ERROR",
      message: message,
      cause: cause,
      retryable: true
    }
  end

  @doc "Builds a `:validation` error. No HTTP call is made when this is returned."
  @spec validation(String.t() | nil, String.t()) :: t()
  def validation(field, message) do
    %__MODULE__{
      type: :validation,
      http_status: 400,
      code: "VALIDATION_ERROR",
      message: message,
      field: field,
      retryable: false
    }
  end

  @doc "Builds a `:decode` error when JSON decoding fails."
  @spec decode(String.t(), term()) :: t()
  def decode(message, cause \\ nil) do
    %__MODULE__{
      type: :decode,
      code: "DECODE_ERROR",
      message: message,
      cause: cause,
      retryable: false
    }
  end

  @doc "Returns a human-readable error message."
  @spec message(t()) :: String.t()
  def message(%__MODULE__{} = err) do
    base = "[#{err.type}] #{err.message}"
    base = if err.field, do: base <> " (field: #{err.field})", else: base
    base = if err.http_status, do: base <> " HTTP #{err.http_status}", else: base
    if err.trace_id, do: base <> " traceId=#{err.trace_id}", else: base
  end

  @doc "Returns `true` when the error is safe to retry."
  @spec retryable?(t()) :: boolean()
  def retryable?(%__MODULE__{retryable: r}), do: r

  @doc "Returns the Setu trace ID, or `nil` if unavailable."
  @spec trace_id(t()) :: String.t() | nil
  def trace_id(%__MODULE__{trace_id: id}), do: id
end
