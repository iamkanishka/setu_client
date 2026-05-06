defmodule SetuClient.Data.KYC.DigiLocker do
  @moduledoc """
  Setu DigiLocker API client.

  Fetch Aadhaar, driving licences, mark sheets, and more from GoI-certified
  issuing authorities with user consent.

  Setu docs: https://docs.setu.co/data/kyc (DigiLocker section)
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.Validation

  @doc """
  Initiates a DigiLocker consent session.

  Redirect the customer to the returned `consentUrl`.

  ### Required params

  - `:redirect_url`

  `POST /api/digilocker/session`
  """
  @spec create_session(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create_session(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :redirect_url) do
      body =
        %{
          "redirectUrl" => params[:redirect_url],
          "webhookUrl" => params[:webhook_url],
          "purpose" => params[:purpose]
        }
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new()

      url = Config.urls(cfg).data_gateway <> "/api/digilocker/session"
      HTTP.json_request(:post, url, Config.kyc_headers(cfg), body, cfg)
    end
  end

  @doc """
  Retrieves the current state of a DigiLocker session.

  `GET /api/digilocker/session/:id`
  """
  @spec get_session(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_session(%Config{} = cfg, session_id) do
    with :ok <- Validation.require_id(session_id, "session_id") do
      url = Config.urls(cfg).data_gateway <> "/api/digilocker/session/#{session_id}"
      HTTP.json_request(:get, url, Config.kyc_headers(cfg), nil, cfg)
    end
  end

  @doc """
  Fetches a specific document type from an authorised session.

  `GET /api/digilocker/session/:id/documents/:type`
  """
  @spec get_document(Config.t(), String.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_document(%Config{} = cfg, session_id, document_type) do
    with :ok <- Validation.require_id(session_id, "session_id"),
         :ok <- Validation.require_id(document_type, "document_type") do
      path = "/api/digilocker/session/#{session_id}/documents/#{document_type}"
      url = Config.urls(cfg).data_gateway <> path
      HTTP.json_request(:get, url, Config.kyc_headers(cfg), nil, cfg)
    end
  end
end
