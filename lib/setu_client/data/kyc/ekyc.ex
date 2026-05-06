defmodule SetuClient.Data.KYC.EKYC do
  @moduledoc """
  Setu Aadhaar eKYC API client.

  ### Flow

  1. `create/2` — initiate request, receive `kycURL`
  2. Redirect customer to `kycURL` for Aadhaar OTP verification
  3. Poll `get/2` or receive webhook until `complete?/1` is `true`

  Status lifecycle: `CREATED → KYC_REQUESTED → SUCCESS | ERROR`

  Setu docs: https://docs.setu.co/data/kyc (eKYC section)
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.Validation

  @doc """
  Initiates an eKYC request. Redirect the customer to the returned `kycURL`.

  ### Optional params

  - `:webhook_url`, `:redirection_url`

  `POST /api/ekyc/`
  """
  @spec create(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create(%Config{} = cfg, params \\ %{}) do
    body =
      %{"webhook_url" => params[:webhook_url], "redirection_url" => params[:redirection_url]}
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)
      |> Map.new()

    url = Config.urls(cfg).data_gateway <> "/api/ekyc/"
    HTTP.json_request(:post, url, Config.kyc_headers(cfg), body, cfg)
  end

  @doc """
  Retrieves status and Aadhaar data. Poll until `complete?/1` returns `true`.

  `GET /api/ekyc/:id`
  """
  @spec get(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get(%Config{} = cfg, id) do
    with :ok <- Validation.require_id(id, "id") do
      url = Config.urls(cfg).data_gateway <> "/api/ekyc/#{id}"
      HTTP.json_request(:get, url, Config.kyc_headers(cfg), nil, cfg)
    end
  end

  @doc "Returns `true` when the eKYC request has completed successfully."
  @spec complete?(map()) :: boolean()
  def complete?(%{"status" => "SUCCESS"}), do: true
  def complete?(_), do: false
end
