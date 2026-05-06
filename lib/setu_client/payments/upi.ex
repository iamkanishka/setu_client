defmodule SetuClient.Payments.UPI do
  @moduledoc """
  Complete UPI Setu (UMAP) API client.

  Covers Flash (DQR / SQR), Collect, TPV, Mandates (recurring / one-time / SBMD),
  mandate operations, pre-debit notifications, execution, refunds, disputes,
  and aggregator merchant onboarding.

  All endpoints authenticate with Bearer tokens managed by `SetuClient.TokenManager`.

  ## Example

      cfg = SetuClient.Config.new(client_id: "...", client_secret: "...")

      {:ok, qr} = SetuClient.Payments.UPI.create_dqr(cfg, merchant_id, %{
        merchant_vpa: "shop@pineaxis",
        amount: 10_000
      })
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.TokenManager
  alias SetuClient.Validation

  # ── Private transport helpers ───────────────────────────────────────────────

  @spec umap_url(Config.t(), String.t()) :: String.t()
  defp umap_url(%Config{} = cfg, path), do: Config.urls(cfg).umap_api <> path

  @spec with_token(Config.t(), (String.t() -> r)) :: r | {:error, Error.t()}
        when r: {:ok, map()} | {:error, Error.t()}
  defp with_token(%Config{} = cfg, fun) do
    case TokenManager.token(cfg) do
      {:ok, token} -> fun.(token)
      {:error, _} = err -> err
    end
  end

  @spec auth_headers(String.t()) :: [{String.t(), String.t()}]
  defp auth_headers(token), do: [{"authorization", "Bearer #{token}"}]

  @spec merchant_headers(String.t(), String.t()) :: [{String.t(), String.t()}]
  defp merchant_headers(token, merchant_id) do
    [{"authorization", "Bearer #{token}"}, {"merchantid", merchant_id}]
  end

  @spec do_get(Config.t(), String.t(), [{String.t(), String.t()}]) ::
          {:ok, map()} | {:error, Error.t()}
  defp do_get(%Config{} = cfg, path, headers) do
    HTTP.json_request(:get, umap_url(cfg, path), headers, nil, cfg)
  end

  @spec do_post(Config.t(), String.t(), [{String.t(), String.t()}], map()) ::
          {:ok, map()} | {:error, Error.t()}
  defp do_post(%Config{} = cfg, path, headers, body) do
    HTTP.json_request(:post, umap_url(cfg, path), headers, body, cfg)
  end

  @spec do_put(Config.t(), String.t(), [{String.t(), String.t()}], map()) ::
          {:ok, map()} | {:error, Error.t()}
  defp do_put(%Config{} = cfg, path, headers, body) do
    HTTP.json_request(:put, umap_url(cfg, path), headers, body, cfg)
  end

  # Converts atom-keyed map to camelCase string-keyed map.
  @spec camelize(map()) :: map()
  defp camelize(params) do
    Map.new(params, fn {k, v} -> {camelize_key(Atom.to_string(k)), v} end)
  end

  @spec camelize_key(String.t()) :: String.t()
  defp camelize_key(str) do
    case String.split(str, "_") do
      [head | tail] -> head <> Enum.map_join(tail, &String.capitalize/1)
    end
  end

  @spec reject_nils(%{optional(String.t()) => term()}) :: %{optional(String.t()) => term()}
  defp reject_nils(m) do
    m
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  # ── Flash — Dynamic QR ─────────────────────────────────────────────────────

  @doc """
  Creates a Dynamic QR (DQR) — a single-use UPI payment link / QR code.

  ### Amount behaviour

  - Only `:amount` → fixed amount displayed, customer cannot change it
  - Only `:min_amount` → customer chooses ≥ min_amount
  - Both → amount displayed, customer can change it

  ### Required params

  - `:merchant_vpa`

  `POST /v1/merchants/dqr`
  """
  @spec create_dqr(Config.t(), String.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_dqr(%Config{} = cfg, merchant_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_param(params, :merchant_vpa) do
      with_token(cfg, fn token ->
        do_post(cfg, "/v1/merchants/dqr", merchant_headers(token, merchant_id), camelize(params))
      end)
    end
  end

  @doc """
  Fetches a Dynamic QR by its ID.

  `GET /v1/merchants/dqr/{id}`
  """
  @spec get_dqr(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_dqr(%Config{} = cfg, merchant_id, dqr_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(dqr_id, "dqr_id") do
      with_token(cfg, fn token ->
        do_get(cfg, "/v1/merchants/dqr/#{dqr_id}", merchant_headers(token, merchant_id))
      end)
    end
  end

  @doc """
  Creates a Static QR (SQR) — permanent multi-use QR for in-store display.

  ### Required params

  - `:merchant_vpa`

  `POST /v1/merchants/sqr`
  """
  @spec create_sqr(Config.t(), String.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_sqr(%Config{} = cfg, merchant_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_param(params, :merchant_vpa) do
      with_token(cfg, fn token ->
        do_post(cfg, "/v1/merchants/sqr", merchant_headers(token, merchant_id), camelize(params))
      end)
    end
  end

  @doc """
  Fetches a Static QR by its ID.

  `GET /v1/merchants/sqr/{id}`
  """
  @spec get_sqr(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_sqr(%Config{} = cfg, merchant_id, sqr_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(sqr_id, "sqr_id") do
      with_token(cfg, fn token ->
        do_get(cfg, "/v1/merchants/sqr/#{sqr_id}", merchant_headers(token, merchant_id))
      end)
    end
  end

  @doc """
  Returns the most recent payment on any product instance (DQR, SQR, TPV, Collect).

  `GET /v1/merchants/payments/product-instances/{id}/last`
  """
  @spec get_last_payment(Config.t(), String.t(), String.t()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_last_payment(%Config{} = cfg, merchant_id, product_instance_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(product_instance_id, "product_instance_id") do
      path = "/v1/merchants/payments/product-instances/#{product_instance_id}/last"

      with_token(cfg, fn token ->
        do_get(cfg, path, merchant_headers(token, merchant_id))
      end)
    end
  end

  @doc """
  Returns the 5 most recent payments on a product instance.

  `GET /v1/merchants/payments/product-instances/{id}/history`
  """
  @spec get_payment_history(Config.t(), String.t(), String.t()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_payment_history(%Config{} = cfg, merchant_id, product_instance_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(product_instance_id, "product_instance_id") do
      path = "/v1/merchants/payments/product-instances/#{product_instance_id}/history"

      with_token(cfg, fn token ->
        do_get(cfg, path, merchant_headers(token, merchant_id))
      end)
    end
  end

  # ── TPV ────────────────────────────────────────────────────────────────────

  @doc """
  Creates a TPV payment link.

  Payment is accepted **only** if the customer pays from the registered bank account.
  Mandatory for SEBI-regulated merchants (mutual funds, equities, bonds).

  ### Required params

  - `:merchant_vpa`
  - `:customer_account` — map with `:ifsc` and `:account_number`

  `POST /v1/merchants/tpv`
  """
  @spec create_tpv(Config.t(), String.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_tpv(%Config{} = cfg, merchant_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_param(params, :merchant_vpa),
         :ok <- validate_customer_account(params) do
      account = Map.get(params, :customer_account, %{})

      body =
        reject_nils(%{
          "merchantVpa" => params[:merchant_vpa],
          "customerAccount" => %{
            "ifsc" => account[:ifsc],
            "accountNumber" => account[:account_number]
          },
          "amount" => params[:amount],
          "minAmount" => params[:min_amount],
          "referenceId" => params[:reference_id],
          "transactionNote" => params[:transaction_note],
          "expiryDate" => params[:expiry_date],
          "metadata" => params[:metadata]
        })

      with_token(cfg, fn token ->
        do_post(cfg, "/v1/merchants/tpv", merchant_headers(token, merchant_id), body)
      end)
    end
  end

  @doc """
  Fetches a TPV link by its ID.

  `GET /v1/merchants/tpv/{id}`
  """
  @spec get_tpv(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_tpv(%Config{} = cfg, merchant_id, tpv_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(tpv_id, "tpv_id") do
      with_token(cfg, fn token ->
        do_get(cfg, "/v1/merchants/tpv/#{tpv_id}", merchant_headers(token, merchant_id))
      end)
    end
  end

  # ── Collect ────────────────────────────────────────────────────────────────

  @doc """
  Verifies whether a customer VPA is valid before creating a collect request.

  `GET /v1/merchants/vpa/validate?vpa={vpa}`
  """
  @spec verify_vpa(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def verify_vpa(%Config{} = cfg, merchant_id, vpa) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(vpa, "vpa") do
      with_token(cfg, fn token ->
        path = "/v1/merchants/vpa/validate?vpa=#{URI.encode_www_form(vpa)}"
        do_get(cfg, path, merchant_headers(token, merchant_id))
      end)
    end
  end

  @doc """
  Creates a UPI Collect request — pushes a notification to the customer's UPI app.

  **Deprecated by NPCI.** Prefer DQR for new integrations.

  ### Required params

  - `:customer_vpa`, `:merchant_vpa`, `:merchant_reference_id`, `:amount` (paise)

  `POST /v1/merchants/collect`
  """
  @spec create_collect(Config.t(), String.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_collect(%Config{} = cfg, merchant_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_param(params, :customer_vpa),
         :ok <- Validation.require_param(params, :merchant_vpa),
         :ok <- Validation.require_positive(params[:amount], "amount") do
      body = params |> Map.put_new(:currency, "INR") |> camelize()

      with_token(cfg, fn token ->
        do_post(cfg, "/v1/merchants/collect", merchant_headers(token, merchant_id), body)
      end)
    end
  end

  @doc """
  Fetches the status of a collect request.

  `GET /v1/merchants/collect/{id}`
  """
  @spec get_collect(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_collect(%Config{} = cfg, merchant_id, collect_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(collect_id, "collect_id") do
      with_token(cfg, fn token ->
        do_get(cfg, "/v1/merchants/collect/#{collect_id}", merchant_headers(token, merchant_id))
      end)
    end
  end

  # ── Mandates ───────────────────────────────────────────────────────────────

  @doc """
  Creates a UPI Mandate — supports recurring, one-time, and SBMD.

  ### Mandate types

  | Type | Key params |
  |------|-----------|
  | Recurring | `frequency: "monthly"`, `purpose: "14"`, `block_funds: false` |
  | One-time | `frequency: "one time"`, `recurrence_value: 0` |
  | SBMD | `frequency: "as presented"`, `purpose: "76"`, `block_funds: true` |

  ### Required params

  `:merchant_vpa`, `:start_date` (ddMMyyyy), `:end_date` (ddMMyyyy), `:frequency`

  `POST /v1/merchants/mandates`
  """
  @spec create_mandate(Config.t(), String.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_mandate(%Config{} = cfg, merchant_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_param(params, :merchant_vpa),
         :ok <- Validation.require_param(params, :start_date),
         :ok <- Validation.require_param(params, :end_date),
         :ok <- Validation.require_param(params, :frequency) do
      with_token(cfg, fn token ->
        do_post(
          cfg,
          "/v1/merchants/mandates",
          merchant_headers(token, merchant_id),
          camelize(params)
        )
      end)
    end
  end

  @doc """
  Retrieves the current status of a mandate.

  `GET /v1/merchants/mandates/{id}`
  """
  @spec get_mandate(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_mandate(%Config{} = cfg, merchant_id, mandate_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(mandate_id, "mandate_id") do
      with_token(cfg, fn token ->
        do_get(cfg, "/v1/merchants/mandates/#{mandate_id}", merchant_headers(token, merchant_id))
      end)
    end
  end

  @doc """
  Updates a mandate's amount limit or end date.

  ### Required params

  - `:merchant_reference_id`

  `PUT /v1/merchants/mandates/{id}/modify`
  """
  @spec update_mandate(Config.t(), String.t(), String.t(), map()) ::
          {:ok, map()} | {:error, Error.t()}
  def update_mandate(%Config{} = cfg, merchant_id, mandate_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(mandate_id, "mandate_id"),
         :ok <- Validation.require_param(params, :merchant_reference_id) do
      with_token(cfg, fn token ->
        path = "/v1/merchants/mandates/#{mandate_id}/modify"
        do_put(cfg, path, merchant_headers(token, merchant_id), camelize(params))
      end)
    end
  end

  @doc """
  Initiates merchant-side mandate revocation.

  `PUT /v1/merchants/mandates/{id}/revoke`
  """
  @spec revoke_mandate(Config.t(), String.t(), String.t(), map()) ::
          {:ok, map()} | {:error, Error.t()}
  def revoke_mandate(%Config{} = cfg, merchant_id, mandate_id, params \\ %{}) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(mandate_id, "mandate_id") do
      with_token(cfg, fn token ->
        path = "/v1/merchants/mandates/#{mandate_id}/revoke"
        do_put(cfg, path, merchant_headers(token, merchant_id), camelize(params))
      end)
    end
  end

  @doc """
  Retrieves the status of a mandate operation (update / revoke / pause / unpause).

  `GET /v1/merchants/mandate-operations/{id}`
  """
  @spec get_mandate_operation(Config.t(), String.t(), String.t()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_mandate_operation(%Config{} = cfg, merchant_id, operation_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(operation_id, "operation_id") do
      with_token(cfg, fn token ->
        path = "/v1/merchants/mandate-operations/#{operation_id}"
        do_get(cfg, path, merchant_headers(token, merchant_id))
      end)
    end
  end

  @doc """
  Sends a pre-debit notification 48–72 hours before mandate execution.

  ### Required params

  - `:amount` (paise), `:execution_date` (ddMMyyyy), `:umn`, `:sequence_number`, `:merchant_reference_id`

  `POST /v1/merchants/mandates/{id}/notify`
  """
  @spec pre_debit_notify(Config.t(), String.t(), String.t(), map()) ::
          {:ok, map()} | {:error, Error.t()}
  def pre_debit_notify(%Config{} = cfg, merchant_id, mandate_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(mandate_id, "mandate_id"),
         :ok <- Validation.require_param(params, :umn),
         :ok <- Validation.require_param(params, :execution_date) do
      with_token(cfg, fn token ->
        path = "/v1/merchants/mandates/#{mandate_id}/notify"
        do_post(cfg, path, merchant_headers(token, merchant_id), camelize(params))
      end)
    end
  end

  @doc """
  Retrieves the status of a pre-debit notification.

  `GET /v1/merchants/mandate-pre-debit-notifications/{id}`
  """
  @spec get_pre_debit_notification(Config.t(), String.t(), String.t()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_pre_debit_notification(%Config{} = cfg, merchant_id, notification_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(notification_id, "notification_id") do
      with_token(cfg, fn token ->
        path = "/v1/merchants/mandate-pre-debit-notifications/#{notification_id}"
        do_get(cfg, path, merchant_headers(token, merchant_id))
      end)
    end
  end

  @doc """
  Executes a mandate — debits the customer's bank account.

  ### Required params

  - `:amount` (paise), `:umn`, `:sequence_number`, `:merchant_reference_id`

  `POST /v1/merchants/mandates/{id}/execute`
  """
  @spec execute_mandate(Config.t(), String.t(), String.t(), map()) ::
          {:ok, map()} | {:error, Error.t()}
  def execute_mandate(%Config{} = cfg, merchant_id, mandate_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(mandate_id, "mandate_id"),
         :ok <- Validation.require_param(params, :umn) do
      with_token(cfg, fn token ->
        path = "/v1/merchants/mandates/#{mandate_id}/execute"
        do_post(cfg, path, merchant_headers(token, merchant_id), camelize(params))
      end)
    end
  end

  @doc """
  Retrieves the status of a mandate execution.

  `GET /v1/merchants/mandate-executions/{id}`
  """
  @spec get_mandate_execution(Config.t(), String.t(), String.t()) ::
          {:ok, map()} | {:error, Error.t()}
  def get_mandate_execution(%Config{} = cfg, merchant_id, execution_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(execution_id, "execution_id") do
      with_token(cfg, fn token ->
        path = "/v1/merchants/mandate-executions/#{execution_id}"
        do_get(cfg, path, merchant_headers(token, merchant_id))
      end)
    end
  end

  # ── Refunds ────────────────────────────────────────────────────────────────

  @doc """
  Initiates a refund for a completed UPI payment (within 60 days).

  ### Required params

  - `:payment_id`, `:amount` (paise), `:merchant_reference_id`

  `POST /v1/merchants/refunds`
  """
  @spec create_refund(Config.t(), String.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_refund(%Config{} = cfg, merchant_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_param(params, :payment_id),
         :ok <- Validation.require_positive(params[:amount], "amount"),
         :ok <- Validation.require_param(params, :merchant_reference_id) do
      body =
        params
        |> Map.put_new(:type, "online")
        |> Map.put_new(:currency, "INR")
        |> camelize()

      with_token(cfg, fn token ->
        do_post(cfg, "/v1/merchants/refunds", merchant_headers(token, merchant_id), body)
      end)
    end
  end

  @doc """
  Retrieves the status of a refund.

  `GET /v1/merchants/refunds/{id}`
  """
  @spec get_refund(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_refund(%Config{} = cfg, merchant_id, refund_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(refund_id, "refund_id") do
      with_token(cfg, fn token ->
        do_get(cfg, "/v1/merchants/refunds/#{refund_id}", merchant_headers(token, merchant_id))
      end)
    end
  end

  # ── Disputes ───────────────────────────────────────────────────────────────

  @doc """
  Retrieves the details of a customer dispute.

  `GET /v1/merchants/disputes/{id}`
  """
  @spec get_dispute(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_dispute(%Config{} = cfg, merchant_id, dispute_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(dispute_id, "dispute_id") do
      with_token(cfg, fn token ->
        do_get(cfg, "/v1/merchants/disputes/#{dispute_id}", merchant_headers(token, merchant_id))
      end)
    end
  end

  @doc """
  Accepts a customer dispute, triggering an automatic refund.

  `PUT /v1/merchants/disputes/{id}/accept`
  """
  @spec accept_dispute(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def accept_dispute(%Config{} = cfg, merchant_id, dispute_id) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(dispute_id, "dispute_id") do
      with_token(cfg, fn token ->
        path = "/v1/merchants/disputes/#{dispute_id}/accept"
        do_put(cfg, path, merchant_headers(token, merchant_id), %{})
      end)
    end
  end

  @doc """
  Contests a dispute by submitting evidence to NPCI.

  ### Required params

  - `:evidence` — base64-encoded document

  `PUT /v1/merchants/disputes/{id}/reject`
  """
  @spec reject_dispute(Config.t(), String.t(), String.t(), map()) ::
          {:ok, map()} | {:error, Error.t()}
  def reject_dispute(%Config{} = cfg, merchant_id, dispute_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_id(dispute_id, "dispute_id"),
         :ok <- Validation.require_param(params, :evidence) do
      with_token(cfg, fn token ->
        path = "/v1/merchants/disputes/#{dispute_id}/reject"
        do_put(cfg, path, merchant_headers(token, merchant_id), camelize(params))
      end)
    end
  end

  # ── Aggregator Merchant Onboarding ─────────────────────────────────────────

  @doc """
  Onboards a new merchant under an aggregator account.

  ### Required params

  - `:aggregator_account_id`, `:business_name`

  `POST /v1/aggregators/merchants`
  """
  @spec create_merchant(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_merchant(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :aggregator_account_id),
         :ok <- Validation.require_param(params, :business_name) do
      with_token(cfg, fn token ->
        do_post(cfg, "/v1/aggregators/merchants", auth_headers(token), camelize(params))
      end)
    end
  end

  @doc """
  Retrieves a merchant by ID (aggregator only).

  `GET /v1/aggregators/merchants/{id}`
  """
  @spec get_merchant(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_merchant(%Config{} = cfg, merchant_id) do
    with :ok <- Validation.require_id(merchant_id, "merchant_id") do
      with_token(cfg, fn token ->
        do_get(cfg, "/v1/aggregators/merchants/#{merchant_id}", auth_headers(token))
      end)
    end
  end

  @doc """
  Checks whether a VPA is available for assignment. Call before `create_vpa/3`.

  `POST /v1/aggregators/vpa/check`
  """
  @spec check_vpa_availability(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def check_vpa_availability(%Config{} = cfg, vpa) do
    with :ok <- Validation.require_id(vpa, "vpa") do
      with_token(cfg, fn token ->
        do_post(cfg, "/v1/aggregators/vpa/check", auth_headers(token), %{"vpa" => vpa})
      end)
    end
  end

  @doc """
  Assigns a VPA to a merchant (aggregator only).

  ### Required params

  - `:vpa`

  `POST /v1/merchants/vpas`
  """
  @spec create_vpa(Config.t(), String.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_vpa(%Config{} = cfg, merchant_id, params) do
    with :ok <- Validation.require_merchant(merchant_id),
         :ok <- Validation.require_param(params, :vpa) do
      with_token(cfg, fn token ->
        do_post(cfg, "/v1/merchants/vpas", merchant_headers(token, merchant_id), camelize(params))
      end)
    end
  end

  # ── Private validators ─────────────────────────────────────────────────────

  @spec validate_customer_account(map()) :: :ok | {:error, Error.t()}
  defp validate_customer_account(params) do
    account = Map.get(params, :customer_account, %{})
    ifsc = account[:ifsc]
    acno = account[:account_number]

    cond do
      not (is_binary(ifsc) and byte_size(ifsc) > 0) ->
        {:error, Error.validation("customer_account.ifsc", "IFSC is required for TPV")}

      not (is_binary(acno) and byte_size(acno) > 0) ->
        {:error,
         Error.validation("customer_account.account_number", "account_number is required for TPV")}

      true ->
        :ok
    end
  end
end
