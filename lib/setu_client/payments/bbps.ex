defmodule SetuClient.Payments.BBPS do
  @moduledoc """
  Setu BBPS BillCollect client.

  Provides `get_transaction/2` for querying settled BBPS transactions, plus
  helper functions for building biller-side bill-fetch responses and
  settlement split objects.

  Setu docs: https://docs.setu.co/payments/bbps
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.TokenManager
  alias SetuClient.Validation

  @spec umap_url(Config.t(), String.t()) :: String.t()
  defp umap_url(%Config{} = cfg, path), do: Config.urls(cfg).umap_api <> path

  @doc """
  Fetches a BBPS transaction by its Setu platform ID.

  `GET /v1/bbps/transactions/{id}`
  """
  @spec get_transaction(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_transaction(%Config{} = cfg, txn_id) do
    with :ok <- Validation.require_id(txn_id, "txn_id") do
      case TokenManager.token(cfg) do
        {:ok, token} ->
          headers = [{"authorization", "Bearer #{token}"}]

          HTTP.json_request(
            :get,
            umap_url(cfg, "/v1/bbps/transactions/#{txn_id}"),
            headers,
            nil,
            cfg
          )

        {:error, _} = err ->
          err
      end
    end
  end

  @doc "Builds a bill-fetch response body for your `/bills/fetch/` endpoint."
  @spec build_bill_fetch_response(map(), list(map())) :: map()
  def build_bill_fetch_response(customer, bills) do
    status = if Enum.empty?(bills), do: "NOT_AVAILABLE", else: "AVAILABLE"
    %{"customer" => customer, "billDetails" => %{"billFetchStatus" => status, "bills" => bills}}
  end

  @doc """
  Builds a bill map for inclusion in a bill-fetch response.

  ### Required

  - `:biller_bill_id`, `:amount` (paise)
  """
  @spec build_bill(map()) :: map()
  def build_bill(params) do
    %{
      "generatedOn" => params[:generated_on],
      "dueDate" => params[:due_date],
      "recurrence" => params[:recurrence] || "ONE_TIME",
      "amountExactness" => params[:amount_exactness] || "EXACT",
      "billerBillID" => params[:biller_bill_id],
      "amount" => %{
        "currencyCode" => params[:currency_code] || "INR",
        "value" => params[:amount]
      },
      "aggregates" => params[:aggregates],
      "settlement" => params[:settlement]
    }
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  @doc "Builds a settlement split object for BBPS payment routing (up to 5 parts)."
  @spec build_settlement(map(), list(map())) :: map()
  def build_settlement(primary_account, parts \\ []) do
    %{
      "primaryAccount" =>
        %{
          "id" => primary_account[:id],
          "ifsc" => primary_account[:ifsc],
          "name" => primary_account[:name]
        }
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new(),
      "parts" => Enum.map(parts, &format_settlement_part/1)
    }
  end

  @spec format_settlement_part(map()) :: map()
  defp format_settlement_part(part) do
    %{
      "account" =>
        %{"id" => get_in(part, [:account, :id]), "ifsc" => get_in(part, [:account, :ifsc])}
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new(),
      "split" => %{"unit" => "INR", "value" => part[:split_value]},
      "remarks" => part[:remarks]
    }
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end
end

defmodule SetuClient.Payments.BillPay do
  @moduledoc """
  Setu BBPS BillPay (agent-side) client.

  Setu docs: https://docs.setu.co/payments/billpay
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.TokenManager
  alias SetuClient.Validation

  @spec umap_url(Config.t(), String.t()) :: String.t()
  defp umap_url(%Config{} = cfg, path), do: Config.urls(cfg).umap_api <> path

  @spec with_token(Config.t(), (String.t() -> r)) :: r | {:error, Error.t()}
        when r: {:ok, map()} | {:error, Error.t()}
  defp with_token(%Config{} = cfg, fun) do
    case TokenManager.token(cfg) do
      {:ok, token} -> fun.(token)
      {:error, _} = err -> err
    end
  end

  @doc """
  Fetches a customer's bill from a BBPS biller.

  ### Required params

  - `:biller_id`, `:customer_identifiers` (map)

  `POST /v1/billpay/bills/fetch`
  """
  @spec fetch_bill(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def fetch_bill(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :biller_id) do
      body = %{
        "billerId" => params[:biller_id],
        "customerIdentifiers" => params[:customer_identifiers] || %{}
      }

      with_token(cfg, fn token ->
        headers = [{"authorization", "Bearer #{token}"}]
        HTTP.json_request(:post, umap_url(cfg, "/v1/billpay/bills/fetch"), headers, body, cfg)
      end)
    end
  end

  @doc """
  Pays a bill through the BBPS network.

  ### Required params

  - `:biller_id`, `:amount` (paise), `:payment_mode`, `:merchant_reference_id`

  `POST /v1/billpay/bills/pay`
  """
  @spec pay_bill(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def pay_bill(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :biller_id),
         :ok <- Validation.require_positive(params[:amount], "amount") do
      body =
        %{
          "billerId" => params[:biller_id],
          "amount" => params[:amount],
          "paymentMode" => params[:payment_mode],
          "merchantReferenceId" => params[:merchant_reference_id],
          "customerIdentifiers" => params[:customer_identifiers] || %{},
          "customerMobile" => params[:customer_mobile]
        }
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new()

      with_token(cfg, fn token ->
        headers = [{"authorization", "Bearer #{token}"}]
        HTTP.json_request(:post, umap_url(cfg, "/v1/billpay/bills/pay"), headers, body, cfg)
      end)
    end
  end
end

defmodule SetuClient.Payments.WhatsApp do
  @moduledoc """
  Setu WhatsApp Collect client.

  Setu docs: https://docs.setu.co/payments/whatsapp-collect
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP
  alias SetuClient.TokenManager
  alias SetuClient.Validation

  @spec umap_url(Config.t(), String.t()) :: String.t()
  defp umap_url(%Config{} = cfg, path), do: Config.urls(cfg).umap_api <> path

  @spec with_token(Config.t(), (String.t() -> r)) :: r | {:error, Error.t()}
        when r: {:ok, map()} | {:error, Error.t()}
  defp with_token(%Config{} = cfg, fun) do
    case TokenManager.token(cfg) do
      {:ok, token} -> fun.(token)
      {:error, _} = err -> err
    end
  end

  @doc """
  Sends a WhatsApp bill payment reminder with an embedded payment link.

  ### Required params

  - `:customer_mobile`, `:bill_amount` (paise), `:biller_bill_id`

  `POST /v1/whatsapp/bills`
  """
  @spec send_reminder(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def send_reminder(%Config{} = cfg, params) do
    with :ok <- Validation.require_param(params, :customer_mobile),
         :ok <- Validation.require_param(params, :biller_bill_id),
         :ok <- Validation.require_positive(params[:bill_amount], "bill_amount") do
      body =
        %{
          "customerMobile" => params[:customer_mobile],
          "customerName" => params[:customer_name],
          "billAmount" => params[:bill_amount],
          "billerBillId" => params[:biller_bill_id],
          "dueDate" => params[:due_date],
          "templateName" => params[:template_name],
          "expiryMinutes" => params[:expiry_minutes],
          "languageCode" => params[:language_code]
        }
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new()

      with_token(cfg, fn token ->
        headers = [{"authorization", "Bearer #{token}"}]
        HTTP.json_request(:post, umap_url(cfg, "/v1/whatsapp/bills"), headers, body, cfg)
      end)
    end
  end

  @doc """
  Fetches the delivery and payment status of a sent reminder.

  `GET /v1/whatsapp/bills/{id}`
  """
  @spec get_reminder_status(Config.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def get_reminder_status(%Config{} = cfg, id) do
    with :ok <- Validation.require_id(id, "id") do
      with_token(cfg, fn token ->
        headers = [{"authorization", "Bearer #{token}"}]
        HTTP.json_request(:get, umap_url(cfg, "/v1/whatsapp/bills/#{id}"), headers, nil, cfg)
      end)
    end
  end
end
