defmodule SetuClient.Config do
  @moduledoc """
  Central configuration struct for the Setu SDK.

  ## Application config

      config :setu,
        client_id: System.get_env("SETU_CLIENT_ID"),
        client_secret: System.get_env("SETU_CLIENT_SECRET"),
        product_instance_id: System.get_env("SETU_PRODUCT_INSTANCE_ID"),
        environment: :sandbox,
        timeout: 30_000,
        max_retries: 3,
        retry_base_delay: 500,
        retry_max_delay: 10_000,
        rate_limit_rps: 100,
        rate_limit_burst: 20

  ## Per-request override

      cfg = SetuClient.Config.new(environment: :production, timeout: 60_000)
  """

  @type environment :: :sandbox | :production

  @type t :: %__MODULE__{
          client_id: String.t() | nil,
          client_secret: String.t() | nil,
          product_instance_id: String.t() | nil,
          environment: environment(),
          timeout: pos_integer(),
          max_retries: non_neg_integer(),
          retry_base_delay: pos_integer(),
          retry_max_delay: pos_integer(),
          rate_limit_rps: pos_integer(),
          rate_limit_burst: pos_integer(),
          telemetry_prefix: [atom()]
        }

  defstruct [
    :client_id,
    :client_secret,
    product_instance_id: nil,
    environment: :sandbox,
    timeout: 30_000,
    max_retries: 3,
    retry_base_delay: 500,
    retry_max_delay: 10_000,
    rate_limit_rps: 100,
    rate_limit_burst: 20,
    telemetry_prefix: [:setu]
  ]

  @base_urls %{
    sandbox: %{
      account_service: "https://accountservice.setu.co",
      umap_api: "https://umap.setu.co/api",
      data_gateway: "https://dg-sandbox.setu.co",
      fiu: "https://fiu-sandbox.setu.co"
    },
    production: %{
      account_service: "https://accountservice.setu.co",
      umap_api: "https://umap.setu.co/api",
      data_gateway: "https://dg.setu.co",
      fiu: "https://fiu.setu.co"
    }
  }

  @doc "Builds a `SetuClient.Config` from application config merged with keyword overrides."
  @spec new(keyword()) :: t()
  def new(overrides \\ []) do
    fields = __struct__() |> Map.from_struct() |> Map.keys()
    app_cfg = Application.get_all_env(:setu)

    base =
      Enum.reduce(fields, %{}, fn key, acc ->
        Map.put(acc, key, Keyword.get(app_cfg, key))
      end)

    merged =
      base
      |> Map.merge(Map.new(overrides))
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)
      |> Map.new()

    struct!(__MODULE__, merged)
  end

  @doc "Returns the resolved base URLs for the config's environment."
  @spec urls(t()) :: %{required(atom()) => String.t()}
  def urls(%__MODULE__{environment: env}), do: Map.fetch!(@base_urls, env)

  @doc "Returns the KYC / AA credential headers derived from the config."
  @spec kyc_headers(t()) :: [{String.t(), String.t()}]
  def kyc_headers(%__MODULE__{} = cfg) do
    base = [
      {"x-client-id", cfg.client_id || ""},
      {"x-client-secret", cfg.client_secret || ""}
    ]

    if cfg.product_instance_id do
      [{"x-product-instance-id", cfg.product_instance_id} | base]
    else
      base
    end
  end

  @doc "Raises `ArgumentError` if required fields are missing or invalid."
  @spec validate!(t()) :: t()
  def validate!(%__MODULE__{} = cfg) do
    unless is_binary(cfg.client_id) and cfg.client_id != "" do
      raise ArgumentError, "SetuClient.Config: client_id is required"
    end

    unless is_binary(cfg.client_secret) and cfg.client_secret != "" do
      raise ArgumentError, "SetuClient.Config: client_secret is required"
    end

    unless cfg.environment in [:sandbox, :production] do
      raise ArgumentError,
            "SetuClient.Config: environment must be :sandbox or :production, " <>
              "got #{inspect(cfg.environment)}"
    end

    cfg
  end
end
