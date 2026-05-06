defmodule SetuClient.Application do
  @moduledoc false

  use Application

  @impl Application
  @spec start(Application.start_type(), term()) :: {:ok, pid()} | {:error, term()}
  def start(_type, _args) do
    children = [
      {Finch, name: SetuClient.Finch, pools: finch_pools()},
      SetuClient.TokenManager,
      SetuClient.RateLimiter,
      SetuClient.Telemetry
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: SetuClient.Supervisor)
  end

  @spec finch_pools() :: %{required(String.t() | :default) => keyword()}
  defp finch_pools do
    %{
      "https://accountservice.setu.co" => [size: 10, count: 1],
      "https://umap.setu.co" => [size: 20, count: 2],
      "https://dg.setu.co" => [size: 10, count: 1],
      "https://dg-sandbox.setu.co" => [size: 10, count: 1],
      "https://fiu.setu.co" => [size: 10, count: 1],
      "https://fiu-sandbox.setu.co" => [size: 10, count: 1],
      :default => [size: 10, count: 1]
    }
  end
end
