defmodule SetuClient.Data.KYC.PAN do
  @moduledoc """
  Setu PAN Verification API client (NSDL).

  Sandbox test values:
  - `ABCDE1234A` — valid PAN
  - `ABCDE1234B` — invalid / blacklisted
  - Any other value — 404 not found

  Setu docs: https://docs.setu.co/data/pan
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP

  @doc """
  Verifies a PAN against NSDL.

  ### Required params

  - `:pan` — exactly 10 characters
  - `:consent` — must be `"Y"` or `"y"`
  - `:reason` — at least 20 characters

  `POST /api/verify/pan`
  """
  @spec verify(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def verify(%Config{} = cfg, params) do
    with :ok <- validate_pan(params[:pan]),
         :ok <- validate_consent(params[:consent]),
         :ok <- validate_reason(params[:reason]) do
      body = %{
        "pan" => params[:pan],
        "consent" => params[:consent],
        "reason" => params[:reason]
      }

      url = Config.urls(cfg).data_gateway <> "/api/verify/pan"
      HTTP.json_request(:post, url, Config.kyc_headers(cfg), body, cfg)
    end
  end

  @doc "Returns `true` when the response indicates a valid PAN."
  @spec valid?(map()) :: boolean()
  def valid?(%{"verification" => "success", "message" => "PAN is valid"}), do: true
  def valid?(_), do: false

  @spec validate_pan(term()) :: :ok | {:error, Error.t()}
  defp validate_pan(pan) when is_binary(pan) and byte_size(pan) == 10, do: :ok

  defp validate_pan(_) do
    {:error, Error.validation("pan", "PAN must be exactly 10 characters")}
  end

  @spec validate_consent(term()) :: :ok | {:error, Error.t()}
  defp validate_consent(c) when c in ["Y", "y"], do: :ok

  defp validate_consent(_) do
    {:error, Error.validation("consent", ~s(consent must be "Y"))}
  end

  @spec validate_reason(term()) :: :ok | {:error, Error.t()}
  defp validate_reason(r) when is_binary(r) and byte_size(r) >= 20, do: :ok

  defp validate_reason(_) do
    {:error, Error.validation("reason", "reason must be at least 20 characters")}
  end
end
