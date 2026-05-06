defmodule SetuClient.ConfigTest do
  use ExUnit.Case, async: true

  alias SetuClient.Config

  describe "new/1" do
    test "accepts keyword overrides" do
      cfg = Config.new(environment: :production, timeout: 60_000)
      assert cfg.environment == :production
      assert cfg.timeout == 60_000
    end

    test "defaults environment to :sandbox when not in app config" do
      cfg = Config.new(client_id: "id", client_secret: "s")
      assert cfg.environment == :sandbox
    end
  end

  describe "urls/1" do
    test "sandbox returns sandbox base URLs" do
      cfg = Config.new(client_id: "id", client_secret: "s")
      urls = Config.urls(cfg)
      assert urls.umap_api == "https://umap.setu.co/api"
      assert urls.fiu =~ "sandbox"
      assert urls.data_gateway =~ "sandbox"
    end

    test "production returns production base URLs" do
      cfg = Config.new(client_id: "id", client_secret: "s", environment: :production)
      urls = Config.urls(cfg)
      assert urls.data_gateway == "https://dg.setu.co"
      assert urls.fiu == "https://fiu.setu.co"
    end
  end

  describe "kyc_headers/1" do
    test "includes x-client-id and x-client-secret" do
      cfg = Config.new(client_id: "cid", client_secret: "csec")
      headers = Config.kyc_headers(cfg)
      assert {"x-client-id", "cid"} in headers
      assert {"x-client-secret", "csec"} in headers
    end

    test "includes x-product-instance-id when set" do
      cfg = Config.new(client_id: "c", client_secret: "s", product_instance_id: "pid")
      headers = Config.kyc_headers(cfg)
      assert {"x-product-instance-id", "pid"} in headers
    end

    test "omits x-product-instance-id when nil" do
      cfg = Config.new(client_id: "c", client_secret: "s")
      headers = Config.kyc_headers(cfg)
      refute Enum.any?(headers, fn {k, _} -> k == "x-product-instance-id" end)
    end
  end

  describe "validate!/1" do
    test "raises when client_id is missing" do
      assert_raise ArgumentError, ~r/client_id/, fn ->
        cfg = Config.new(client_secret: "s")
        Config.validate!(cfg)
      end
    end

    test "raises when client_secret is missing" do
      assert_raise ArgumentError, ~r/client_secret/, fn ->
        cfg = Config.new(client_id: "id")
        Config.validate!(cfg)
      end
    end

    test "raises for invalid environment" do
      assert_raise ArgumentError, ~r/environment/, fn ->
        cfg = Config.new(client_id: "id", client_secret: "s", environment: :unknown)
        Config.validate!(cfg)
      end
    end

    test "returns cfg unchanged when valid" do
      cfg = Config.new(client_id: "id", client_secret: "s")
      assert Config.validate!(cfg) == cfg
    end
  end
end
