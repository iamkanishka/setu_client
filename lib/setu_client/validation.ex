defmodule SetuClient.Validation do
  @moduledoc """
  Shared client-side validation helpers used by all Setu SDK modules.

  All functions return `:ok` on success or `{:error, %SetuClient.Error{type: :validation}}`.
  """

  alias SetuClient.Error

  @doc "Returns `:ok` when `params[key]` is a non-empty binary."
  @spec require_param(map(), atom()) :: :ok | {:error, Error.t()}
  def require_param(params, key) do
    val = Map.get(params, key)

    if is_binary(val) and byte_size(val) > 0 do
      :ok
    else
      {:error, Error.validation(Atom.to_string(key), "#{key} is required")}
    end
  end

  @doc "Returns `:ok` when `val` is a positive integer."
  @spec require_positive(term(), String.t()) :: :ok | {:error, Error.t()}
  def require_positive(val, _field) when is_integer(val) and val > 0, do: :ok

  def require_positive(_val, field) do
    {:error, Error.validation(field, "#{field} must be a positive integer (in paise)")}
  end

  @doc "Returns `:ok` when `id` is a non-empty binary."
  @spec require_id(term(), String.t()) :: :ok | {:error, Error.t()}
  def require_id(id, _field) when is_binary(id) and byte_size(id) > 0, do: :ok

  def require_id(_id, field) do
    {:error, Error.validation(field, "#{field} is required")}
  end

  @doc "Returns `:ok` when `id` is a non-empty binary (alias for readability)."
  @spec require_merchant(term()) :: :ok | {:error, Error.t()}
  def require_merchant(id) when is_binary(id) and byte_size(id) > 0, do: :ok

  def require_merchant(_id) do
    {:error, Error.validation("merchant_id", "merchant_id is required")}
  end
end
