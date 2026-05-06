defmodule SetuClient.Payments.UPITest do
  use ExUnit.Case, async: true

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.Payments.UPI

  @cfg Config.new(client_id: "tid", client_secret: "tsec", environment: :sandbox)
  @mid "merchant-001"

  describe "create_dqr/3" do
    test "requires non-empty merchant_id" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               UPI.create_dqr(@cfg, "", %{merchant_vpa: "m@upi"})
    end

    test "requires nil merchant_id" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               UPI.create_dqr(@cfg, nil, %{merchant_vpa: "m@upi"})
    end

    test "requires merchant_vpa" do
      assert {:error, %Error{type: :validation, field: "merchant_vpa"}} =
               UPI.create_dqr(@cfg, @mid, %{})
    end
  end

  describe "get_dqr/3" do
    test "requires merchant_id" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               UPI.get_dqr(@cfg, "", "dqr-1")
    end

    test "requires dqr_id" do
      assert {:error, %Error{type: :validation, field: "dqr_id"}} =
               UPI.get_dqr(@cfg, @mid, "")
    end
  end

  describe "create_sqr/3" do
    test "requires merchant_id" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               UPI.create_sqr(@cfg, nil, %{merchant_vpa: "m@upi"})
    end

    test "requires merchant_vpa" do
      assert {:error, %Error{type: :validation, field: "merchant_vpa"}} =
               UPI.create_sqr(@cfg, @mid, %{})
    end
  end

  describe "create_tpv/3" do
    test "requires merchant_id" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               UPI.create_tpv(@cfg, "", %{
                 merchant_vpa: "m@upi",
                 customer_account: %{ifsc: "HDFC0001", account_number: "123"}
               })
    end

    test "requires merchant_vpa" do
      assert {:error, %Error{type: :validation, field: "merchant_vpa"}} =
               UPI.create_tpv(@cfg, @mid, %{
                 customer_account: %{ifsc: "HDFC0001", account_number: "123"}
               })
    end

    test "requires customer_account ifsc" do
      assert {:error, %Error{type: :validation, field: "customer_account.ifsc"}} =
               UPI.create_tpv(@cfg, @mid, %{
                 merchant_vpa: "m@upi",
                 customer_account: %{account_number: "123"}
               })
    end

    test "requires customer_account account_number" do
      assert {:error, %Error{type: :validation, field: "customer_account.account_number"}} =
               UPI.create_tpv(@cfg, @mid, %{
                 merchant_vpa: "m@upi",
                 customer_account: %{ifsc: "HDFC0001"}
               })
    end
  end

  describe "verify_vpa/3" do
    test "requires merchant_id" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               UPI.verify_vpa(@cfg, "", "c@upi")
    end

    test "requires vpa" do
      assert {:error, %Error{type: :validation, field: "vpa"}} =
               UPI.verify_vpa(@cfg, @mid, "")
    end
  end

  describe "create_collect/3" do
    test "requires customer_vpa" do
      assert {:error, %Error{type: :validation, field: "customer_vpa"}} =
               UPI.create_collect(@cfg, @mid, %{merchant_vpa: "m@upi", amount: 1_000})
    end

    test "requires merchant_vpa" do
      assert {:error, %Error{type: :validation, field: "merchant_vpa"}} =
               UPI.create_collect(@cfg, @mid, %{customer_vpa: "c@upi", amount: 1_000})
    end

    test "requires positive amount" do
      assert {:error, %Error{type: :validation, field: "amount"}} =
               UPI.create_collect(@cfg, @mid, %{
                 customer_vpa: "c@upi",
                 merchant_vpa: "m@upi",
                 amount: 0
               })
    end

    test "rejects nil amount" do
      assert {:error, %Error{type: :validation, field: "amount"}} =
               UPI.create_collect(@cfg, @mid, %{customer_vpa: "c@upi", merchant_vpa: "m@upi"})
    end
  end

  describe "create_mandate/3" do
    test "requires merchant_id" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               UPI.create_mandate(@cfg, "", %{
                 merchant_vpa: "m@upi",
                 start_date: "01012025",
                 end_date: "01012030",
                 frequency: "monthly"
               })
    end

    test "requires merchant_vpa" do
      assert {:error, %Error{type: :validation, field: "merchant_vpa"}} =
               UPI.create_mandate(@cfg, @mid, %{
                 start_date: "01012025",
                 end_date: "01012030",
                 frequency: "monthly"
               })
    end

    test "requires start_date" do
      assert {:error, %Error{type: :validation, field: "start_date"}} =
               UPI.create_mandate(@cfg, @mid, %{
                 merchant_vpa: "m@upi",
                 end_date: "01012030",
                 frequency: "monthly"
               })
    end

    test "requires end_date" do
      assert {:error, %Error{type: :validation, field: "end_date"}} =
               UPI.create_mandate(@cfg, @mid, %{
                 merchant_vpa: "m@upi",
                 start_date: "01012025",
                 frequency: "monthly"
               })
    end

    test "requires frequency" do
      assert {:error, %Error{type: :validation, field: "frequency"}} =
               UPI.create_mandate(@cfg, @mid, %{
                 merchant_vpa: "m@upi",
                 start_date: "01012025",
                 end_date: "01012030"
               })
    end
  end

  describe "update_mandate/4" do
    test "requires merchant_reference_id" do
      assert {:error, %Error{type: :validation, field: "merchant_reference_id"}} =
               UPI.update_mandate(@cfg, @mid, "mandate-1", %{})
    end
  end

  describe "pre_debit_notify/4" do
    test "requires umn" do
      assert {:error, %Error{type: :validation, field: "umn"}} =
               UPI.pre_debit_notify(@cfg, @mid, "m1", %{execution_date: "15042025"})
    end

    test "requires execution_date" do
      assert {:error, %Error{type: :validation, field: "execution_date"}} =
               UPI.pre_debit_notify(@cfg, @mid, "m1", %{umn: "abc@upi"})
    end
  end

  describe "execute_mandate/4" do
    test "requires umn" do
      assert {:error, %Error{type: :validation, field: "umn"}} =
               UPI.execute_mandate(@cfg, @mid, "m1", %{})
    end
  end

  describe "create_refund/3" do
    test "requires payment_id" do
      assert {:error, %Error{type: :validation, field: "payment_id"}} =
               UPI.create_refund(@cfg, @mid, %{amount: 1_000, merchant_reference_id: "r1"})
    end

    test "requires positive amount" do
      assert {:error, %Error{type: :validation, field: "amount"}} =
               UPI.create_refund(@cfg, @mid, %{
                 payment_id: "p1",
                 amount: -100,
                 merchant_reference_id: "r1"
               })
    end

    test "requires merchant_reference_id" do
      assert {:error, %Error{type: :validation, field: "merchant_reference_id"}} =
               UPI.create_refund(@cfg, @mid, %{payment_id: "p1", amount: 1_000})
    end
  end

  describe "reject_dispute/4" do
    test "requires evidence" do
      assert {:error, %Error{type: :validation, field: "evidence"}} =
               UPI.reject_dispute(@cfg, @mid, "d1", %{})
    end
  end

  describe "create_merchant/2" do
    test "requires aggregator_account_id" do
      assert {:error, %Error{type: :validation, field: "aggregator_account_id"}} =
               UPI.create_merchant(@cfg, %{business_name: "Acme"})
    end

    test "requires business_name" do
      assert {:error, %Error{type: :validation, field: "business_name"}} =
               UPI.create_merchant(@cfg, %{aggregator_account_id: "agg1"})
    end
  end

  describe "check_vpa_availability/2" do
    test "requires vpa" do
      assert {:error, %Error{type: :validation, field: "vpa"}} =
               UPI.check_vpa_availability(@cfg, "")
    end
  end
end
