defmodule SetuClient.Data.KYC.BAV do
  @moduledoc """
  Setu Bank Account Verification (BAV / penny-drop) client.

  Credits ₹1 to the target account to confirm it exists and retrieve the
  registered account holder name.

  Two modes:
  - **Sync** — single blocking call, result returned immediately
  - **Async** — initiate then poll / receive webhook

  Setu docs: https://docs.setu.co/data/bav
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.Validation

  @spec build_account_body(map()) :: map()
  defp build_account_body(params) do
    %{
      "accountNumber" => params[:account_number],
      "ifsc" => params[:ifsc],
      "name" => params[:name]
    }
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  @doc """
  Performs a synchronous penny-drop verification.

  ### Required params

  - `:account_number`, `:ifsc`

  `POST /api/verify/ban/sync`
  """
  @spec verify_sync(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def verify_sync(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :account_number),
         :ok <- Validation.require_param(params, :ifsc) do
      url = Config.urls(cfg).data_gateway <> "/api/verify/ban/sync"
      HTTP.json_request(:post, url, Config.kyc_headers(cfg), build_account_body(params), cfg)
    end
  end

  @doc """
  Initiates an async penny-drop. Poll `get_async_status/2` for the result.

  `POST /api/verify/ban/async`
  """
  @spec verify_async(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def verify_async(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :account_number),
         :ok <- Validation.require_param(params, :ifsc) do
      url = Config.urls(cfg).data_gateway <> "/api/verify/ban/async"
      HTTP.json_request(:post, url, Config.kyc_headers(cfg), build_account_body(params), cfg)
    end
  end

  @doc """
  Retrieves the result of an async BAV request.

  `GET /api/verify/ban/async/:id`
  """
  @spec get_async_status(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_async_status(%Config{} = cfg, id) do
    with :ok <- Validation.require_id(id, "id") do
      url = Config.urls(cfg).data_gateway <> "/api/verify/ban/async/#{id}"
      HTTP.json_request(:get, url, Config.kyc_headers(cfg), nil, cfg)
    end
  end
end
