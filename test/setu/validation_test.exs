defmodule SetuClient.ValidationTest do
  use ExUnit.Case, async: true

  alias SetuClient.Error
  alias SetuClient.Validation

  describe "require_param/2" do
    test "returns :ok for non-empty binary value" do
      assert :ok = Validation.require_param(%{name: "Rahul"}, :name)
    end

    test "returns error when key is missing" do
      assert {:error, %Error{type: :validation, field: "name"}} =
               Validation.require_param(%{}, :name)
    end

    test "returns error when value is empty string" do
      assert {:error, %Error{type: :validation, field: "vpa"}} =
               Validation.require_param(%{vpa: ""}, :vpa)
    end

    test "returns error when value is nil" do
      assert {:error, %Error{type: :validation, field: "amount"}} =
               Validation.require_param(%{amount: nil}, :amount)
    end

    test "returns error when value is an integer (not binary)" do
      assert {:error, %Error{type: :validation, field: "id"}} =
               Validation.require_param(%{id: 123}, :id)
    end
  end

  describe "require_positive/2" do
    test "returns :ok for positive integer" do
      assert :ok = Validation.require_positive(1_000, "amount")
      assert :ok = Validation.require_positive(1, "amount")
    end

    test "returns error for zero" do
      assert {:error, %Error{type: :validation, field: "amount"}} =
               Validation.require_positive(0, "amount")
    end

    test "returns error for negative" do
      assert {:error, %Error{type: :validation, field: "amount"}} =
               Validation.require_positive(-100, "amount")
    end

    test "returns error for nil" do
      assert {:error, %Error{type: :validation, field: "amount"}} =
               Validation.require_positive(nil, "amount")
    end

    test "returns error for float" do
      assert {:error, %Error{type: :validation, field: "amount"}} =
               Validation.require_positive(10.5, "amount")
    end
  end

  describe "require_id/2" do
    test "returns :ok for non-empty binary" do
      assert :ok = Validation.require_id("abc-123", "id")
    end

    test "returns error for empty string" do
      assert {:error, %Error{type: :validation, field: "id"}} =
               Validation.require_id("", "id")
    end

    test "returns error for nil" do
      assert {:error, %Error{type: :validation, field: "dqr_id"}} =
               Validation.require_id(nil, "dqr_id")
    end
  end

  describe "require_merchant/1" do
    test "returns :ok for non-empty binary" do
      assert :ok = Validation.require_merchant("merchant-001")
    end

    test "returns error for nil" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               Validation.require_merchant(nil)
    end

    test "returns error for empty string" do
      assert {:error, %Error{type: :validation, field: "merchant_id"}} =
               Validation.require_merchant("")
    end
  end
end
