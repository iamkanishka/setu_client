import Config

config :setu,
  client_id: "test-client-id",
  client_secret: "test-client-secret",
  product_instance_id: "test-product-instance-id",
  environment: :sandbox,
  timeout: 5_000,
  max_retries: 0,
  rate_limit_rps: 1_000,
  rate_limit_burst: 100
