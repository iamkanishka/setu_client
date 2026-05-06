import Config

config :setu,
  client_id: nil,
  client_secret: nil,
  product_instance_id: nil,
  environment: :sandbox,
  timeout: 30_000,
  max_retries: 3,
  retry_base_delay: 500,
  retry_max_delay: 10_000,
  rate_limit_rps: 100,
  rate_limit_burst: 20,
  telemetry_prefix: [:setu]

import_config "#{config_env()}.exs"
