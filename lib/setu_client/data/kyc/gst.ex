defmodule SetuClient.Data.KYC.GST do
  @moduledoc """
  Setu GSTIN Verification API client.

  Sandbox test values:
  - `27AAICB3918J1CT` — valid, no additional address
  - `27AAICB3919J1CT` — valid, with additional place of business

  Setu docs: https://docs.setu.co/data/gst
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP

  @doc """
  Verifies a GSTIN.

  ### Required params

  - `:gstin` — exactly 15 characters

  `POST /api/verify/gst`
  """
  @spec verify(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def verify(%Config{} = cfg, params) do
    gstin = params[:gstin] || ""

    if is_binary(gstin) and byte_size(gstin) == 15 do
      url = Config.urls(cfg).data_gateway <> "/api/verify/gst"
      HTTP.json_request(:post, url, Config.kyc_headers(cfg), %{"gstin" => gstin}, cfg)
    else
      {:error, Error.validation("gstin", "GSTIN must be exactly 15 characters")}
    end
  end

  @doc "Returns `true` when the GST registration status is `\"Active\"`."
  @spec active?(map()) :: boolean()
  def active?(%{"data" => %{"company" => %{"status" => "Active"}}}), do: true
  def active?(_), do: false
end
