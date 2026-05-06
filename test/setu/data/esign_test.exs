defmodule SetuClient.Data.ESignTest do
  use ExUnit.Case, async: true

  alias SetuClient.Config
  alias SetuClient.Data.ESign
  alias SetuClient.Error

  @cfg Config.new(client_id: "tid", client_secret: "tsec")
  @valid_signer %{name: "Rahul Sharma", mobile: "9999999999"}

  describe "create/2" do
    test "requires document_base64" do
      assert {:error, %Error{type: :validation, field: "document_base64"}} =
               ESign.create(@cfg, %{document_name: "Doc", signers: [@valid_signer]})
    end

    test "requires document_name" do
      assert {:error, %Error{type: :validation, field: "document_name"}} =
               ESign.create(@cfg, %{document_base64: "abc=", signers: [@valid_signer]})
    end

    test "requires at least one signer" do
      assert {:error, %Error{type: :validation, field: "signers"}} =
               ESign.create(@cfg, %{
                 document_base64: "abc=",
                 document_name: "Doc",
                 signers: []
               })
    end

    test "rejects nil signers" do
      assert {:error, %Error{type: :validation, field: "signers"}} =
               ESign.create(@cfg, %{document_base64: "abc=", document_name: "Doc"})
    end

    test "rejects more than 6 signers" do
      signers = Enum.map(1..7, fn i -> %{name: "Signer #{i}", mobile: "99999999#{i}#{i}"} end)

      assert {:error, %Error{type: :validation, field: "signers"}} =
               ESign.create(@cfg, %{
                 document_base64: "abc=",
                 document_name: "Doc",
                 signers: signers
               })
    end

    test "requires signer name" do
      assert {:error, %Error{type: :validation}} =
               ESign.create(@cfg, %{
                 document_base64: "abc=",
                 document_name: "Doc",
                 signers: [%{mobile: "9999999999"}]
               })
    end

    test "requires signer mobile" do
      assert {:error, %Error{type: :validation}} =
               ESign.create(@cfg, %{
                 document_base64: "abc=",
                 document_name: "Doc",
                 signers: [%{name: "Rahul"}]
               })
    end

    test "passes validation with 6 valid signers" do
      signers = Enum.map(1..6, fn i -> %{name: "Signer #{i}", mobile: "99999999#{i}0"} end)

      result =
        ESign.create(@cfg, %{
          document_base64: "abc=",
          document_name: "Doc",
          signers: signers
        })

      # Fails at network, not validation
      refute match?({:error, %Error{type: :validation}}, result)
    end
  end

  describe "get/2" do
    test "requires non-empty id" do
      assert {:error, %Error{type: :validation, field: "id"}} = ESign.get(@cfg, "")
    end

    test "requires binary id" do
      assert {:error, %Error{type: :validation, field: "id"}} = ESign.get(@cfg, nil)
    end
  end

  describe "download/2" do
    test "requires non-empty id" do
      assert {:error, %Error{type: :validation, field: "id"}} = ESign.download(@cfg, "")
    end
  end

  describe "complete?/1" do
    test "returns true for COMPLETED" do
      assert ESign.complete?(%{"status" => "COMPLETED"})
    end

    test "returns false for other statuses" do
      refute ESign.complete?(%{"status" => "PENDING"})
      refute ESign.complete?(%{"status" => "CREATED"})
      refute ESign.complete?(%{})
    end
  end
end
