defmodule SetuClient.Data.AATest do
  use ExUnit.Case, async: true

  alias SetuClient.Config
  alias SetuClient.Data.AA
  alias SetuClient.Error

  @cfg Config.new(client_id: "tid", client_secret: "tsec")

  describe "create_consent/2" do
    test "requires vua" do
      assert {:error, %Error{type: :validation, field: "vua"}} =
               AA.create_consent(@cfg, %{
                 fetch_type: "ONETIME",
                 consent_types: ["PROFILE"],
                 fi_types: ["DEPOSIT"],
                 consent_duration: %{unit: "MONTH", value: 1}
               })
    end

    test "requires fetch_type" do
      assert {:error, %Error{type: :validation, field: "fetch_type"}} =
               AA.create_consent(@cfg, %{
                 vua: "9999999999",
                 consent_types: ["PROFILE"],
                 fi_types: ["DEPOSIT"],
                 consent_duration: %{unit: "MONTH", value: 1}
               })
    end

    test "requires consent_duration or consent_date_range" do
      assert {:error, %Error{type: :validation, field: "consent_duration"}} =
               AA.create_consent(@cfg, %{
                 vua: "9999999999",
                 fetch_type: "ONETIME",
                 consent_types: ["PROFILE"],
                 fi_types: ["DEPOSIT"]
               })
    end

    test "accepts consent_date_range as alternative to consent_duration" do
      result =
        AA.create_consent(@cfg, %{
          vua: "9999999999",
          fetch_type: "ONETIME",
          consent_types: ["PROFILE"],
          fi_types: ["DEPOSIT"],
          consent_date_range: %{from: "2025-01-01T00:00:00Z", to: "2025-12-31T23:59:59Z"}
        })

      # Fails at network, not validation
      refute match?({:error, %Error{type: :validation}}, result)
    end

    test "requires at least one consent type" do
      assert {:error, %Error{type: :validation, field: "consent_types"}} =
               AA.create_consent(@cfg, %{
                 vua: "9999999999",
                 fetch_type: "ONETIME",
                 fi_types: ["DEPOSIT"],
                 consent_duration: %{unit: "MONTH", value: 1}
               })
    end

    test "requires fi_types" do
      assert {:error, %Error{type: :validation, field: "fi_types"}} =
               AA.create_consent(@cfg, %{
                 vua: "9999999999",
                 fetch_type: "ONETIME",
                 consent_types: ["PROFILE"],
                 consent_duration: %{unit: "MONTH", value: 1}
               })
    end

    test "requires data_range when TRANSACTIONS in consent_types" do
      assert {:error, %Error{type: :validation, field: "data_range"}} =
               AA.create_consent(@cfg, %{
                 vua: "9999999999",
                 fetch_type: "ONETIME",
                 consent_types: ["TRANSACTIONS"],
                 fi_types: ["DEPOSIT"],
                 consent_duration: %{unit: "MONTH", value: 1}
               })
    end

    test "does not require data_range for non-TRANSACTIONS types" do
      result =
        AA.create_consent(@cfg, %{
          vua: "9999999999",
          fetch_type: "ONETIME",
          consent_types: ["PROFILE"],
          fi_types: ["DEPOSIT"],
          consent_duration: %{unit: "MONTH", value: 1}
        })

      refute match?({:error, %Error{type: :validation}}, result)
    end
  end

  describe "get_consent/3" do
    test "requires non-empty consent_id" do
      assert {:error, %Error{type: :validation, field: "consent_id"}} =
               AA.get_consent(@cfg, "")
    end
  end

  describe "revoke_consent/2" do
    test "requires non-empty consent_id" do
      assert {:error, %Error{type: :validation, field: "consent_id"}} =
               AA.revoke_consent(@cfg, "")
    end
  end

  describe "create_multi_consent/2" do
    test "requires at least one mandatory consent" do
      assert {:error, %Error{type: :validation, field: "mandatory_consents"}} =
               AA.create_multi_consent(@cfg, %{mandatory_consents: []})
    end

    test "requires mandatory_consents key to be present" do
      assert {:error, %Error{type: :validation, field: "mandatory_consents"}} =
               AA.create_multi_consent(@cfg, %{})
    end
  end

  describe "create_data_session/2" do
    test "requires consent_id" do
      assert {:error, %Error{type: :validation, field: "consent_id"}} =
               AA.create_data_session(@cfg, %{})
    end

    test "passes validation with consent_id present" do
      result = AA.create_data_session(@cfg, %{consent_id: "consent-1"})
      # fails at network not validation
      refute match?({:error, %Error{type: :validation}}, result)
    end
  end

  describe "get_data_session/2" do
    test "requires non-empty session_id" do
      assert {:error, %Error{type: :validation, field: "session_id"}} =
               AA.get_data_session(@cfg, "")
    end
  end

  describe "fetch_fi_data/2" do
    test "requires non-empty session_id" do
      assert {:error, %Error{type: :validation, field: "session_id"}} =
               AA.fetch_fi_data(@cfg, "")
    end
  end

  describe "context helpers" do
    test "with_account_type/1" do
      assert %{"key" => "accounttype", "value" => "SAVINGS"} =
               AA.with_account_type("SAVINGS")
    end

    test "with_fip_filter/1" do
      assert %{"key" => "fipId", "value" => "HDFC-FIP"} =
               AA.with_fip_filter("HDFC-FIP")
    end

    test "with_exclude_fips/1" do
      assert %{"key" => "excludeFipIds", "value" => "SBI-FIP"} =
               AA.with_exclude_fips("SBI-FIP")
    end

    test "with_account_selection_mode/1" do
      assert %{"key" => "accountSelectionMode", "value" => "multi"} =
               AA.with_account_selection_mode("multi")
    end

    test "with_transaction_type/1" do
      assert %{"key" => "transactionType", "value" => "debit"} =
               AA.with_transaction_type("debit")
    end

    test "with_purpose_description/1" do
      assert %{"key" => "purposeDescription", "value" => "Loan underwriting"} =
               AA.with_purpose_description("Loan underwriting")
    end
  end
end
