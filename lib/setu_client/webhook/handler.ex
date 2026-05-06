defmodule SetuClient.Webhook.Callbacks do
  @moduledoc """
  Behaviour defining the webhook callback interface.

  Implement this in your module and pass it to `SetuClient.Webhook.Handler`.
  Default no-op implementations are provided via `use SetuClient.Webhook.Callbacks`.

  ## Example

      defmodule MyApp.SetuCallbacks do
        use SetuClient.Webhook.Callbacks

        @impl SetuClient.Webhook.Callbacks
        def handle_payment(%{"eventType" => "payment.success"} = event) do
          MyApp.Orders.mark_paid(event["merchantReferenceId"])
          :ok
        end

        def handle_payment(_event), do: :ok

        @impl SetuClient.Webhook.Callbacks
        def handle_consent(event) do
          if SetuClient.Webhook.Handler.consent_active?(event) do
            MyApp.AA.create_data_session(SetuClient.Webhook.Handler.consent_id(event))
          end

          :ok
        end
      end
  """

  @doc "Called for payment events: initiated, pending, success, failed."
  @callback handle_payment(event :: map()) :: :ok | {:error, term()}

  @doc "Called for all mandate status and mandate operation events."
  @callback handle_mandate(event :: map()) :: :ok | {:error, term()}

  @doc "Called for refund.pending and refund.successful events."
  @callback handle_refund(event :: map()) :: :ok | {:error, term()}

  @doc "Called for all dispute_* events."
  @callback handle_dispute(event :: map()) :: :ok | {:error, term()}

  @doc "Called for CONSENT_STATUS_UPDATE events."
  @callback handle_consent(event :: map()) :: :ok | {:error, term()}

  @doc "Called for SESSION_STATUS_UPDATE events."
  @callback handle_session(event :: map()) :: :ok | {:error, term()}

  @doc "Called for BBPS BILL_SETTLEMENT_STATUS events."
  @callback handle_bbps_settlement(event :: map()) :: :ok | {:error, term()}

  @doc "Called for unrecognised event types."
  @callback handle_unknown(event :: map()) :: :ok | {:error, term()}

  @optional_callbacks [
    handle_payment: 1,
    handle_mandate: 1,
    handle_refund: 1,
    handle_dispute: 1,
    handle_consent: 1,
    handle_session: 1,
    handle_bbps_settlement: 1,
    handle_unknown: 1
  ]

  @doc false
  defmacro __using__(_opts) do
    quote do
      @behaviour SetuClient.Webhook.Callbacks

      @impl SetuClient.Webhook.Callbacks
      def handle_payment(_event), do: :ok

      @impl SetuClient.Webhook.Callbacks
      def handle_mandate(_event), do: :ok

      @impl SetuClient.Webhook.Callbacks
      def handle_refund(_event), do: :ok

      @impl SetuClient.Webhook.Callbacks
      def handle_dispute(_event), do: :ok

      @impl SetuClient.Webhook.Callbacks
      def handle_consent(_event), do: :ok

      @impl SetuClient.Webhook.Callbacks
      def handle_session(_event), do: :ok

      @impl SetuClient.Webhook.Callbacks
      def handle_bbps_settlement(_event), do: :ok

      @impl SetuClient.Webhook.Callbacks
      def handle_unknown(event) do
        require Logger

        Logger.debug(
          "[Setu] Unknown webhook event: #{inspect(Map.get(event, "eventType") || Map.get(event, "type"))}"
        )

        :ok
      end

      defoverridable SetuClient.Webhook.Callbacks
    end
  end
end

defmodule SetuClient.Webhook.Handler do
  @moduledoc """
  Unified webhook dispatcher for all Setu notification events.

  ## Supported event categories

  **UPI Setu**
  - `payment.initiated/pending/success/failed`
  - `mandate.initiated/live/rejected/paused/revoked/updated`
  - `mandate_operation.create/update/revoke/execute/notify.*`
  - `refund.pending/successful`
  - `dispute_created/open/closed/in_review/won/lost`

  **Account Aggregator**
  - `CONSENT_STATUS_UPDATE`
  - `SESSION_STATUS_UPDATE`

  **BBPS**
  - Auto-detected from payload shape (`partnerDetails` + `events` keys)

  ## Plug usage (when `plug` dep is present)

      # In your router
      post "/webhooks/setu", SetuClient.Webhook.Handler, callbacks: MyApp.SetuCallbacks

  ## Direct dispatch

      body = read_request_body(conn)
      SetuClient.Webhook.Handler.dispatch_raw(body, MyApp.SetuCallbacks)
  """

  require Logger

  @payment_events ~w(
    payment.initiated
    payment.pending
    payment.success
    payment.failed
  )

  @mandate_events ~w(
    mandate.initiated
    mandate.live
    mandate.rejected
    mandate.paused
    mandate.revoked
    mandate.updated
    mandate_operation.create.initiated
    mandate_operation.create.success
    mandate_operation.create.failed
    mandate_operation.update.initiated
    mandate_operation.update.success
    mandate_operation.update.failed
    mandate_operation.revoke.initiated
    mandate_operation.revoke.success
    mandate_operation.revoke.failed
    mandate_operation.execute.success
    mandate_operation.execute.failed
    mandate_operation.notify.success
    mandate_operation.notify.failed
  )

  @refund_events ~w(refund.pending refund.successful)

  @dispute_events ~w(
    dispute_created
    dispute_open
    dispute_closed
    dispute_in_review
    dispute_won
    dispute_lost
  )

  @consent_event "CONSENT_STATUS_UPDATE"
  @session_event "SESSION_STATUS_UPDATE"

  # ── Optional Plug integration ───────────────────────────────────────────────

  if Code.ensure_loaded?(Plug) do
    @behaviour Plug

    @impl Plug
    @spec init(keyword()) :: keyword()
    def init(opts), do: opts

    @impl Plug
    @spec call(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
    def call(conn, opts) do
      callbacks = Keyword.fetch!(opts, :callbacks)
      {:ok, body, conn} = Plug.Conn.read_body(conn)

      case Jason.decode(body) do
        {:ok, event} ->
          dispatch(event, callbacks)
          Plug.Conn.send_resp(conn, 200, "ok")

        {:error, _} ->
          Logger.warning("[SetuClient.Webhook] Could not decode request body")
          Plug.Conn.send_resp(conn, 400, "bad request")
      end
    end
  end

  # ── Public API ─────────────────────────────────────────────────────────────

  @doc """
  Dispatches a decoded webhook event map to the appropriate callback.

      {:ok, event} = Jason.decode(raw_body)
      SetuClient.Webhook.Handler.dispatch(event, MyApp.SetuCallbacks)
  """
  @spec dispatch(map(), module()) :: :ok
  def dispatch(event, callbacks) when is_map(event) and is_atom(callbacks) do
    event_type = Map.get(event, "eventType") || Map.get(event, "type", "")
    route_event(event_type, event, callbacks)
  end

  @doc """
  Parses raw JSON and dispatches. Returns `{:error, :decode}` on bad JSON.
  """
  @spec dispatch_raw(String.t(), module()) :: :ok | {:error, :decode}
  def dispatch_raw(body, callbacks) when is_binary(body) and is_atom(callbacks) do
    case Jason.decode(body) do
      {:ok, event} ->
        dispatch(event, callbacks)

      {:error, _} ->
        Logger.warning("[SetuClient.Webhook] Failed to decode webhook body")
        {:error, :decode}
    end
  end

  # ── Event helper functions ─────────────────────────────────────────────────

  @doc "Returns the event type string from a decoded webhook event map."
  @spec event_type(map()) :: String.t()
  def event_type(event) do
    Map.get(event, "eventType") || Map.get(event, "type", "unknown")
  end

  @doc "Returns the consent ID from an AA consent notification."
  @spec consent_id(map()) :: String.t() | nil
  def consent_id(event), do: Map.get(event, "consentId")

  @doc "Returns the data session ID from an AA session notification."
  @spec session_id(map()) :: String.t() | nil
  def session_id(event), do: Map.get(event, "dataSessionId")

  @doc "Returns the consent status from an AA consent notification data field."
  @spec consent_status(map()) :: String.t() | nil
  def consent_status(event), do: get_in(event, ["data", "status"])

  @doc "Returns the session status from an AA session notification data field."
  @spec session_status(map()) :: String.t() | nil
  def session_status(event), do: get_in(event, ["data", "status"])

  @doc "Returns `true` when the event is a successful payment."
  @spec payment_successful?(map()) :: boolean()
  def payment_successful?(%{"eventType" => "payment.success"}), do: true
  def payment_successful?(_), do: false

  @doc "Returns `true` when the consent status in the event is `\"ACTIVE\"`."
  @spec consent_active?(map()) :: boolean()
  def consent_active?(%{"data" => %{"status" => "ACTIVE"}}), do: true
  def consent_active?(_), do: false

  @doc "Returns `true` when the session status in the event is `\"COMPLETED\"`."
  @spec session_completed?(map()) :: boolean()
  def session_completed?(%{"data" => %{"status" => "COMPLETED"}}), do: true
  def session_completed?(_), do: false

  # ── Routing ────────────────────────────────────────────────────────────────

  @spec route_event(String.t(), map(), module()) :: :ok
  defp route_event(event_type, event, callbacks) do
    cond do
      event_type in @payment_events ->
        safe_call(callbacks, :handle_payment, event)

      event_type in @mandate_events ->
        safe_call(callbacks, :handle_mandate, event)

      event_type in @refund_events ->
        safe_call(callbacks, :handle_refund, event)

      event_type in @dispute_events ->
        safe_call(callbacks, :handle_dispute, event)

      event_type == @consent_event ->
        safe_call(callbacks, :handle_consent, event)

      event_type == @session_event ->
        safe_call(callbacks, :handle_session, event)

      bbps_settlement?(event) ->
        safe_call(callbacks, :handle_bbps_settlement, event)

      true ->
        safe_call(callbacks, :handle_unknown, event)
    end
  end

  @spec bbps_settlement?(map()) :: boolean()
  defp bbps_settlement?(event) do
    Map.has_key?(event, "events") and Map.has_key?(event, "partnerDetails")
  end

  @type callback_name ::
          :handle_payment
          | :handle_mandate
          | :handle_refund
          | :handle_dispute
          | :handle_consent
          | :handle_session
          | :handle_bbps_settlement
          | :handle_unknown

  @spec safe_call(module(), callback_name(), map()) :: :ok
  defp safe_call(callbacks, fun, event) do
    _ = apply(callbacks, fun, [event])
    :ok
  rescue
    e ->
      Logger.error(
        "[SetuClient.Webhook] #{inspect(callbacks)}.#{fun} raised: #{inspect(e)}\n" <>
          Exception.format_stacktrace(__STACKTRACE__)
      )

      :ok
  end
end
