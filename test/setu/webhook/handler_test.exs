defmodule SetuClient.Webhook.HandlerTest do
  use ExUnit.Case, async: true

  alias SetuClient.Webhook.Handler

  defmodule TestCallbacks do
    use SetuClient.Webhook.Callbacks

    @impl SetuClient.Webhook.Callbacks
    def handle_payment(event) do
      send(self(), {:payment, event["eventType"]})
      :ok
    end

    @impl SetuClient.Webhook.Callbacks
    def handle_mandate(event) do
      send(self(), {:mandate, event["eventType"]})
      :ok
    end

    @impl SetuClient.Webhook.Callbacks
    def handle_refund(event) do
      send(self(), {:refund, event["eventType"]})
      :ok
    end

    @impl SetuClient.Webhook.Callbacks
    def handle_dispute(event) do
      send(self(), {:dispute, event["eventType"]})
      :ok
    end

    @impl SetuClient.Webhook.Callbacks
    def handle_consent(event) do
      send(self(), {:consent, event["type"]})
      :ok
    end

    @impl SetuClient.Webhook.Callbacks
    def handle_session(event) do
      send(self(), {:session, event["type"]})
      :ok
    end

    @impl SetuClient.Webhook.Callbacks
    def handle_bbps_settlement(event) do
      send(self(), {:bbps, event})
      :ok
    end

    @impl SetuClient.Webhook.Callbacks
    def handle_unknown(event) do
      send(self(), {:unknown, event})
      :ok
    end
  end

  # ── Payment routing ─────────────────────────────────────────────────────────

  for event_type <- ~w(payment.initiated payment.pending payment.success payment.failed) do
    @event_type event_type
    test "routes #{event_type} to handle_payment" do
      Handler.dispatch(%{"eventType" => @event_type}, TestCallbacks)
      assert_received {:payment, @event_type}
    end
  end

  # ── Mandate routing ─────────────────────────────────────────────────────────

  for event_type <- ~w(
        mandate.initiated mandate.live mandate.rejected mandate.paused
        mandate.revoked mandate.updated
        mandate_operation.create.initiated mandate_operation.create.success
        mandate_operation.create.failed mandate_operation.update.initiated
        mandate_operation.update.success mandate_operation.update.failed
        mandate_operation.revoke.initiated mandate_operation.revoke.success
        mandate_operation.revoke.failed mandate_operation.execute.success
        mandate_operation.execute.failed mandate_operation.notify.success
        mandate_operation.notify.failed
      ) do
    @event_type event_type
    test "routes #{event_type} to handle_mandate" do
      Handler.dispatch(%{"eventType" => @event_type}, TestCallbacks)
      assert_received {:mandate, @event_type}
    end
  end

  # ── Refund routing ──────────────────────────────────────────────────────────

  for event_type <- ~w(refund.pending refund.successful) do
    @event_type event_type
    test "routes #{event_type} to handle_refund" do
      Handler.dispatch(%{"eventType" => @event_type}, TestCallbacks)
      assert_received {:refund, @event_type}
    end
  end

  # ── Dispute routing ─────────────────────────────────────────────────────────

  for event_type <-
        ~w(dispute_created dispute_open dispute_closed dispute_in_review dispute_won dispute_lost) do
    @event_type event_type
    test "routes #{event_type} to handle_dispute" do
      Handler.dispatch(%{"eventType" => @event_type}, TestCallbacks)
      assert_received {:dispute, @event_type}
    end
  end

  # ── AA routing ──────────────────────────────────────────────────────────────

  test "routes CONSENT_STATUS_UPDATE to handle_consent" do
    Handler.dispatch(%{"type" => "CONSENT_STATUS_UPDATE", "consentId" => "c1"}, TestCallbacks)
    assert_received {:consent, "CONSENT_STATUS_UPDATE"}
  end

  test "routes SESSION_STATUS_UPDATE to handle_session" do
    Handler.dispatch(%{"type" => "SESSION_STATUS_UPDATE"}, TestCallbacks)
    assert_received {:session, "SESSION_STATUS_UPDATE"}
  end

  # ── BBPS routing ────────────────────────────────────────────────────────────

  test "routes BBPS settlement by payload shape" do
    event = %{
      "partnerDetails" => %{"appID" => "app-1"},
      "events" => [%{"type" => "BILL_SETTLEMENT_STATUS"}]
    }

    Handler.dispatch(event, TestCallbacks)
    assert_received {:bbps, _}
  end

  # ── Unknown / fallback ──────────────────────────────────────────────────────

  test "routes unknown event type to handle_unknown" do
    Handler.dispatch(%{"eventType" => "some.future.event"}, TestCallbacks)
    assert_received {:unknown, _}
  end

  test "routes empty event map to handle_unknown" do
    Handler.dispatch(%{}, TestCallbacks)
    assert_received {:unknown, _}
  end

  # ── dispatch_raw/2 ──────────────────────────────────────────────────────────

  test "dispatch_raw decodes JSON and dispatches" do
    body = Jason.encode!(%{"eventType" => "payment.success"})
    Handler.dispatch_raw(body, TestCallbacks)
    assert_received {:payment, "payment.success"}
  end

  test "dispatch_raw returns {:error, :decode} for invalid JSON" do
    assert {:error, :decode} = Handler.dispatch_raw("not{json", TestCallbacks)
  end

  # ── Helper functions ────────────────────────────────────────────────────────

  describe "event_type/1" do
    test "reads eventType field" do
      assert "payment.success" = Handler.event_type(%{"eventType" => "payment.success"})
    end

    test "falls back to type field" do
      assert "CONSENT_STATUS_UPDATE" =
               Handler.event_type(%{"type" => "CONSENT_STATUS_UPDATE"})
    end

    test "returns 'unknown' for empty map" do
      assert "unknown" = Handler.event_type(%{})
    end
  end

  describe "payment_successful?/1" do
    test "returns true for payment.success" do
      assert Handler.payment_successful?(%{"eventType" => "payment.success"})
    end

    test "returns false for other events" do
      refute Handler.payment_successful?(%{"eventType" => "payment.failed"})
      refute Handler.payment_successful?(%{})
    end
  end

  describe "consent_active?/1" do
    test "returns true when status is ACTIVE" do
      assert Handler.consent_active?(%{"data" => %{"status" => "ACTIVE"}})
    end

    test "returns false for non-ACTIVE status" do
      refute Handler.consent_active?(%{"data" => %{"status" => "PENDING"}})
      refute Handler.consent_active?(%{})
    end
  end

  describe "session_completed?/1" do
    test "returns true when status is COMPLETED" do
      assert Handler.session_completed?(%{"data" => %{"status" => "COMPLETED"}})
    end

    test "returns false for non-COMPLETED status" do
      refute Handler.session_completed?(%{"data" => %{"status" => "PARTIAL"}})
      refute Handler.session_completed?(%{})
    end
  end

  describe "consent_id/1" do
    test "extracts consentId field" do
      assert "c1" = Handler.consent_id(%{"consentId" => "c1"})
    end

    test "returns nil when not present" do
      assert nil == Handler.consent_id(%{})
    end
  end

  describe "session_id/1" do
    test "extracts dataSessionId field" do
      assert "s1" = Handler.session_id(%{"dataSessionId" => "s1"})
    end

    test "returns nil when not present" do
      assert nil == Handler.session_id(%{})
    end
  end

  # ── use SetuClient.Webhook.Callbacks ──────────────────────────────────────────────

  describe "use SetuClient.Webhook.Callbacks" do
    defmodule DefaultCb do
      use SetuClient.Webhook.Callbacks
    end

    test "all default callbacks return :ok" do
      assert :ok = DefaultCb.handle_payment(%{})
      assert :ok = DefaultCb.handle_mandate(%{})
      assert :ok = DefaultCb.handle_refund(%{})
      assert :ok = DefaultCb.handle_dispute(%{})
      assert :ok = DefaultCb.handle_consent(%{})
      assert :ok = DefaultCb.handle_session(%{})
      assert :ok = DefaultCb.handle_bbps_settlement(%{})
      assert :ok = DefaultCb.handle_unknown(%{})
    end

    test "callbacks are overridable" do
      defmodule OverrideCb do
        use SetuClient.Webhook.Callbacks

        @impl SetuClient.Webhook.Callbacks
        def handle_payment(_event), do: {:ok, :overridden}
      end

      assert {:ok, :overridden} = OverrideCb.handle_payment(%{})
      assert :ok = OverrideCb.handle_mandate(%{})
    end
  end
end
