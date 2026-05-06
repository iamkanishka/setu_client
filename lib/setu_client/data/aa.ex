defmodule SetuClient.Data.AA do
  @moduledoc """
  Setu Account Aggregator FIU API client.

  ## Flow

  1. **Consent** — `create_consent/2`, `get_consent/3`, `revoke_consent/2`, `create_multi_consent/2`
  2. **Data fetch** — `create_data_session/2`, `get_data_session/2`, `fetch_fi_data/2`
  3. **Utilities** — `get_last_fetch_status/2`, `list_data_sessions/2`

  ## Example

      {:ok, consent} = SetuClient.Data.AA.create_consent(cfg, %{
        vua: "9999999999",
        fetch_type: "ONETIME",
        consent_types: ["TRANSACTIONS"],
        fi_types: ["DEPOSIT"],
        consent_duration: %{unit: "MONTH", value: 1},
        data_range: %{from: from_dt, to: to_dt}
      })

      # Redirect customer to consent["url"]

      {:ok, session} = SetuClient.Data.AA.create_data_session(cfg, %{consent_id: consent["id"]})
      {:ok, fi_data} = SetuClient.Data.AA.fetch_fi_data(cfg, session["id"])

  Setu docs: https://docs.setu.co/data/account-aggregator
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.Validation

  @spec fiu_url(Config.t(), String.t()) :: String.t()
  defp fiu_url(%Config{} = cfg, path), do: Config.urls(cfg).fiu <> path

  @spec kyc_req(Config.t(), :get | :post, String.t()) :: {:ok, map()} | {:error, Error.t()}
  @spec kyc_req(Config.t(), :get | :post, String.t(), map() | nil) ::
          {:ok, map()} | {:error, Error.t()}
  defp kyc_req(%Config{} = cfg, method, path, body \\ nil) do
    HTTP.json_request(method, fiu_url(cfg, path), Config.kyc_headers(cfg), body, cfg)
  end

  # ── Consent ────────────────────────────────────────────────────────────────

  @doc """
  Creates an AA consent request.

  Redirect the customer to the `url` in the response.

  ### Required

  - `:vua` — mobile `"9999999999"` or handle `"9999999999@onemoney"`
  - `:fetch_type` — `"ONETIME"` or `"PERIODIC"`
  - `:consent_types` — list: `"PROFILE"`, `"SUMMARY"`, `"TRANSACTIONS"`
  - `:fi_types` — list: `"DEPOSIT"`, `"MUTUAL_FUNDS"`, etc.
  - One of `:consent_duration` `%{unit, value}` or `:consent_date_range` `%{from, to}`
  - `:data_range` — required when `"TRANSACTIONS"` is in `:consent_types`

  `POST /consents`
  """
  @spec create_consent(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_consent(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :vua),
         :ok <- Validation.require_param(params, :fetch_type),
         :ok <- validate_consent_duration(params),
         :ok <- validate_consent_types(params),
         :ok <- validate_fi_types(params) do
      kyc_req(cfg, :post, "/consents", build_consent_body(params))
    end
  end

  @doc """
  Retrieves the status of a consent request.

  Pass `expanded: true` for the full consent configuration.

  `GET /consents/:id[?expanded=true]`
  """
  @spec get_consent(Config.t(), String.t(), boolean()) :: {:ok, map()} | {:error, Error.t()}
  def get_consent(%Config{} = cfg, consent_id, expanded \\ false) do
    with :ok <- Validation.require_id(consent_id, "consent_id") do
      suffix = if expanded, do: "?expanded=true", else: ""
      kyc_req(cfg, :get, "/consents/#{consent_id}#{suffix}")
    end
  end

  @doc """
  Revokes an active consent.

  `POST /v2/consents/:id/revoke`
  """
  @spec revoke_consent(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def revoke_consent(%Config{} = cfg, consent_id) do
    with :ok <- Validation.require_id(consent_id, "consent_id") do
      kyc_req(cfg, :post, "/v2/consents/#{consent_id}/revoke")
    end
  end

  @doc """
  Merges two consent requests into a single approval flow.

  `POST /v2/consents/collection`
  """
  @spec create_multi_consent(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_multi_consent(%Config{} = cfg, params) do
    mandatory = Map.get(params, :mandatory_consents, [])

    if Enum.empty?(mandatory) do
      {:error,
       Error.validation("mandatory_consents", "at least one mandatory consent ID is required")}
    else
      body = %{
        "mandatoryConsents" => mandatory,
        "optionalConsents" => Map.get(params, :optional_consents, [])
      }

      kyc_req(cfg, :post, "/v2/consents/collection", body)
    end
  end

  @doc """
  Returns the timestamp and FIP list of the most recent data fetch.

  `GET /v2/consents/:id/fetch/status`
  """
  @spec get_last_fetch_status(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_last_fetch_status(%Config{} = cfg, consent_id) do
    with :ok <- Validation.require_id(consent_id, "consent_id") do
      kyc_req(cfg, :get, "/v2/consents/#{consent_id}/fetch/status")
    end
  end

  @doc """
  Lists all non-expired data sessions for a consent.

  `GET /v2/consents/:id/data-sessions`
  """
  @spec list_data_sessions(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def list_data_sessions(%Config{} = cfg, consent_id) do
    with :ok <- Validation.require_id(consent_id, "consent_id") do
      kyc_req(cfg, :get, "/v2/consents/#{consent_id}/data-sessions")
    end
  end

  # ── Data fetch ─────────────────────────────────────────────────────────────

  @doc """
  Creates a data fetch session against an ACTIVE consent.

  Poll `get_data_session/2` or wait for `SESSION_STATUS_UPDATE` webhook.

  ### Required

  - `:consent_id`

  `POST /v2/sessions`
  """
  @spec create_data_session(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_data_session(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :consent_id) do
      body =
        %{
          "consentId" => params[:consent_id],
          "format" => params[:format] || "json",
          "DataRange" => params[:fip_data_range]
        }
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new()

      kyc_req(cfg, :post, "/v2/sessions", body)
    end
  end

  @doc """
  Retrieves the current status of a data session.

  `GET /v2/sessions/:id`
  """
  @spec get_data_session(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_data_session(%Config{} = cfg, session_id) do
    with :ok <- Validation.require_id(session_id, "session_id") do
      kyc_req(cfg, :get, "/v2/sessions/#{session_id}")
    end
  end

  @doc """
  Fetches FI data for a `COMPLETED` or `PARTIAL` session.

  `GET /v2/sessions/:id/fetch`
  """
  @spec fetch_fi_data(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def fetch_fi_data(%Config{} = cfg, session_id) do
    with :ok <- Validation.require_id(session_id, "session_id") do
      kyc_req(cfg, :get, "/v2/sessions/#{session_id}/fetch")
    end
  end

  # ── Context helpers ────────────────────────────────────────────────────────

  @doc "Returns a context param filtering by account type (`\"SAVINGS\"` | `\"CURRENT\"`)."
  @spec with_account_type(String.t()) :: map()
  def with_account_type(type), do: %{"key" => "accounttype", "value" => type}

  @doc "Returns a context param restricting consent to specific FIP IDs (comma-separated)."
  @spec with_fip_filter(String.t()) :: map()
  def with_fip_filter(fip_ids), do: %{"key" => "fipId", "value" => fip_ids}

  @doc "Returns a context param excluding specific FIP IDs (comma-separated)."
  @spec with_exclude_fips(String.t()) :: map()
  def with_exclude_fips(fip_ids), do: %{"key" => "excludeFipIds", "value" => fip_ids}

  @doc "Returns a context param for account selection mode (`\"single\"` | `\"multi\"` | `\"multi-opt-out\"`)."
  @spec with_account_selection_mode(String.t()) :: map()
  def with_account_selection_mode(mode), do: %{"key" => "accountSelectionMode", "value" => mode}

  @doc "Returns a context param filtering by transaction type (`\"debit\"` | `\"credit\"`)."
  @spec with_transaction_type(String.t()) :: map()
  def with_transaction_type(type), do: %{"key" => "transactionType", "value" => type}

  @doc "Returns a context param with a custom consent purpose description."
  @spec with_purpose_description(String.t()) :: map()
  def with_purpose_description(desc), do: %{"key" => "purposeDescription", "value" => desc}

  # ── Private ────────────────────────────────────────────────────────────────

  @spec validate_consent_duration(map()) :: :ok | {:error, Error.t()}
  defp validate_consent_duration(params) do
    has_duration = Map.has_key?(params, :consent_duration)
    has_range = Map.has_key?(params, :consent_date_range)

    if has_duration or has_range do
      :ok
    else
      {:error,
       Error.validation("consent_duration", "consent_duration or consent_date_range is required")}
    end
  end

  @spec validate_consent_types(map()) :: :ok | {:error, Error.t()}
  defp validate_consent_types(params) do
    types = Map.get(params, :consent_types, [])

    cond do
      Enum.empty?(types) ->
        {:error, Error.validation("consent_types", "at least one consent type is required")}

      "TRANSACTIONS" in types and not Map.has_key?(params, :data_range) ->
        {:error,
         Error.validation(
           "data_range",
           "data_range is required when consent_types includes TRANSACTIONS"
         )}

      true ->
        :ok
    end
  end

  @spec validate_fi_types(map()) :: :ok | {:error, Error.t()}
  defp validate_fi_types(params) do
    types = Map.get(params, :fi_types, [])

    if Enum.empty?(types) do
      {:error, Error.validation("fi_types", "at least one FI type is required")}
    else
      :ok
    end
  end

  @spec build_consent_body(map()) :: map()
  defp build_consent_body(params) do
    base = %{
      "vua" => params[:vua],
      "fetchType" => params[:fetch_type],
      "consentMode" => params[:consent_mode],
      "consentTypes" => params[:consent_types],
      "fiTypes" => params[:fi_types],
      "purpose" => params[:purpose],
      "dataRange" => format_date_range(params[:data_range]),
      "dataLife" => format_duration(params[:data_life]),
      "frequency" => format_frequency(params[:frequency]),
      "dataFilter" => params[:data_filter],
      "redirectUrl" => params[:redirect_url],
      "context" => params[:context],
      "consentDuration" => format_duration(params[:consent_duration]),
      "consentDateRange" => format_date_range(params[:consent_date_range])
    }

    base =
      case params[:tags] do
        nil -> base
        tags -> Map.put(base, "additionalParams", %{"tags" => tags})
      end

    base
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  @spec format_duration(nil | %{unit: term(), value: integer()} | map()) :: map() | nil
  defp format_duration(nil), do: nil
  defp format_duration(%{unit: u, value: v}), do: %{"unit" => u, "value" => Integer.to_string(v)}
  defp format_duration(d) when is_map(d), do: d

  @spec format_date_range(nil | %{from: term(), to: term()} | map()) :: map() | nil
  defp format_date_range(nil), do: nil
  defp format_date_range(%{from: f, to: t}), do: %{"from" => f, "to" => t}
  defp format_date_range(d) when is_map(d), do: d

  @spec format_frequency(nil | %{unit: term(), value: term()} | map()) :: map() | nil
  defp format_frequency(nil), do: nil
  defp format_frequency(%{unit: u, value: v}), do: %{"unit" => u, "value" => v}
  defp format_frequency(f) when is_map(f), do: f
end
