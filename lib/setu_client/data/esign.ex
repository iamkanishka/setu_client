defmodule SetuClient.Data.ESign do
  @moduledoc """
  Setu Aadhaar eSign API client.

  Legally enforceable Aadhaar-based electronic signatures on PDF documents.
  Supports up to 6 signers. Built on NSDL and eMudra infrastructure.

  ### Flow

  1. `create/2` — upload base64 PDF, specify signers
  2. Redirect each signer to their URL from `signerUrls`
  3. Poll `get/2` or receive webhook until `complete?/1` returns `true`
  4. `download/2` — retrieve the signed PDF as base64

  Setu docs: https://docs.setu.co/data/esign
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.Validation

  @spec dg_url(Config.t(), String.t()) :: String.t()
  defp dg_url(%Config{} = cfg, path), do: Config.urls(cfg).data_gateway <> path

  @doc """
  Initiates an Aadhaar eSign workflow.

  ### Required params

  - `:document_base64` — base64-encoded PDF
  - `:document_name`
  - `:signers` — list of 1–6 maps, each with `:name` and `:mobile`

  `POST /api/esign/request`
  """
  @spec create(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def create(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :document_base64),
         :ok <- Validation.require_param(params, :document_name),
         :ok <- validate_signers(params[:signers]) do
      body =
        %{
          "documentBase64" => params[:document_base64],
          "documentName" => params[:document_name],
          "signers" => format_signers(params[:signers]),
          "redirectUrl" => params[:redirect_url],
          "webhookUrl" => params[:webhook_url],
          "expiryMinutes" => params[:expiry_minutes]
        }
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new()

      HTTP.json_request(
        :post,
        dg_url(cfg, "/api/esign/request"),
        Config.kyc_headers(cfg),
        body,
        cfg
      )
    end
  end

  @doc """
  Retrieves the current status of an eSign request.

  `GET /api/esign/request/:id`
  """
  @spec get(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get(%Config{} = cfg, id) do
    with :ok <- Validation.require_id(id, "id") do
      HTTP.json_request(
        :get,
        dg_url(cfg, "/api/esign/request/#{id}"),
        Config.kyc_headers(cfg),
        nil,
        cfg
      )
    end
  end

  @doc """
  Downloads the signed PDF as a base64 string.

  Call only after `complete?/1` returns `true`.

  `GET /api/esign/request/:id/download`
  """
  @spec download(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def download(%Config{} = cfg, id) do
    with :ok <- Validation.require_id(id, "id") do
      url = dg_url(cfg, "/api/esign/request/#{id}/download")
      HTTP.json_request(:get, url, Config.kyc_headers(cfg), nil, cfg)
    end
  end

  @doc "Returns `true` when all signers have signed (status == `\"COMPLETED\"`)."
  @spec complete?(map()) :: boolean()
  def complete?(%{"status" => "COMPLETED"}), do: true
  def complete?(_), do: false

  # ── Private ────────────────────────────────────────────────────────────────

  @spec validate_signers(term()) :: :ok | {:error, Error.t()}
  defp validate_signers(nil) do
    {:error, Error.validation("signers", "at least one signer is required")}
  end

  defp validate_signers([]) do
    {:error, Error.validation("signers", "at least one signer is required")}
  end

  defp validate_signers(signers) when length(signers) > 6 do
    {:error, Error.validation("signers", "maximum 6 signers are supported")}
  end

  defp validate_signers(signers) do
    signers
    |> Enum.with_index()
    |> Enum.reduce_while(:ok, fn {signer, idx}, _acc ->
      case validate_signer(signer, idx) do
        :ok -> {:cont, :ok}
        err -> {:halt, err}
      end
    end)
  end

  @spec validate_signer(map(), non_neg_integer()) :: :ok | {:error, Error.t()}
  defp validate_signer(signer, idx) do
    name = signer[:name]
    mobile = signer[:mobile]

    cond do
      not (is_binary(name) and byte_size(name) > 0) ->
        {:error, Error.validation("signers[#{idx}].name", "signer name is required")}

      not (is_binary(mobile) and byte_size(mobile) > 0) ->
        {:error, Error.validation("signers[#{idx}].mobile", "signer mobile is required")}

      true ->
        :ok
    end
  end

  @spec format_signers(list(map())) :: list(map())
  defp format_signers(signers), do: Enum.map(signers, &format_signer/1)

  @spec format_signer(map()) :: map()
  defp format_signer(signer) do
    %{
      "name" => signer[:name],
      "mobile" => signer[:mobile],
      "email" => signer[:email],
      "signaturePosition" => format_signature_position(signer[:signature_position])
    }
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  @spec format_signature_position(map() | nil) :: map() | nil
  defp format_signature_position(nil), do: nil

  defp format_signature_position(pos) do
    %{
      "page" => pos[:page],
      "x" => pos[:x],
      "y" => pos[:y],
      "width" => pos[:width],
      "height" => pos[:height]
    }
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end
end
