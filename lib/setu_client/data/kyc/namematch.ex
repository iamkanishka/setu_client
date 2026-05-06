defmodule SetuClient.Data.KYC.NameMatch do
  @moduledoc """
  Setu Name Match API client.

  Returns optimistic and pessimistic match scores for two name strings.

  | Score range | Match type             |
  |-------------|------------------------|
  | 99–100%     | `COMPLETE_MATCH`       |
  | 85–99%      | `HIGH_PARTIAL_MATCH`   |
  | 70–85%      | `MODERATE_PARTIAL_MATCH` |
  | 45–70%      | `LOW_PARTIAL_MATCH`    |
  | 0–45%       | `NO_MATCH`             |

  Recommended starting threshold: 70–75%.

  Setu docs: https://docs.setu.co/data/match-apis
  """

  alias SetuClient.Config
  alias SetuClient.Error
  alias SetuClient.HTTP

  @doc """
  Compares two names and returns optimistic / pessimistic match scores.

  ### Required params

  - `:name1`, `:name2` — max 100 chars each; only `.`, `'`, `-` special chars allowed

  `POST /api/match/v1/name`
  """
  @spec match(Config.t(), map()) :: {:ok, map()} | {:error, Error.t()}
  def match(%Config{} = cfg, params) do
    with :ok <- validate_name(params[:name1], "name1"),
         :ok <- validate_name(params[:name2], "name2") do
      url = Config.urls(cfg).data_gateway <> "/api/match/v1/name"
      body = %{"name1" => params[:name1], "name2" => params[:name2]}
      HTTP.json_request(:post, url, Config.kyc_headers(cfg), body, cfg)
    end
  end

  @doc "Returns `true` when the optimistic match percentage is >= `threshold`."
  @spec match?(map(), number()) :: boolean()
  def match?(response, threshold \\ 75.0) do
    pct = get_in(response, ["optimistic_match_output", "match_percentage"]) || 0
    pct >= threshold
  end

  @doc "Returns `true` when the pessimistic match percentage is >= `threshold`."
  @spec strict_match?(map(), number()) :: boolean()
  def strict_match?(response, threshold \\ 75.0) do
    pct = get_in(response, ["pessimistic_match_output", "match_percentage"]) || 0
    pct >= threshold
  end

  @spec validate_name(term(), String.t()) :: :ok | {:error, Error.t()}
  defp validate_name(name, _)
       when is_binary(name) and byte_size(name) > 0 and byte_size(name) <= 100,
       do: :ok

  defp validate_name(name, field) when is_binary(name) and byte_size(name) > 100 do
    {:error, Error.validation(field, "#{field} must not exceed 100 characters")}
  end

  defp validate_name(_name, field) do
    {:error, Error.validation(field, "#{field} is required")}
  end
end
