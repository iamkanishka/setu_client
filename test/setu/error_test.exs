defmodule SetuClient.ErrorTest do
  use ExUnit.Case, async: true

  alias SetuClient.Error

  describe "api/4" do
    test "retryable for 5xx and 429" do
      for status <- [429, 500, 502, 503, 504] do
        assert Error.api(status, "E", "m").retryable, "expected retryable for #{status}"
      end
    end

    test "not retryable for 4xx (except 429)" do
      for status <- [400, 401, 403, 404, 422] do
        refute Error.api(status, "E", "m").retryable, "expected not retryable for #{status}"
      end
    end

    test "sets type, code, message, trace_id" do
      err = Error.api(404, "NOT_FOUND", "resource not found", "trace-1")
      assert err.type == :api
      assert err.http_status == 404
      assert err.code == "NOT_FOUND"
      assert err.message == "resource not found"
      assert err.trace_id == "trace-1"
    end

    test "defaults trace_id to nil" do
      assert Error.api(500, "E", "m").trace_id == nil
    end
  end

  describe "auth/3" do
    test "never retryable" do
      refute Error.auth(401, "Unauthorized").retryable
      refute Error.auth(403, "Forbidden").retryable
    end

    test "type is :auth, code is AUTH_ERROR" do
      err = Error.auth(401, "msg")
      assert err.type == :auth
      assert err.code == "AUTH_ERROR"
    end
  end

  describe "rate_limit/2" do
    test "always retryable" do
      assert Error.rate_limit().retryable
    end

    test "stores trace_id and retry_after" do
      err = Error.rate_limit("tid", "30")
      assert err.trace_id == "tid"
      assert err.retry_after == "30"
      assert err.type == :rate_limit
      assert err.http_status == 429
    end
  end

  describe "network/2" do
    test "always retryable" do
      assert Error.network("conn refused").retryable
    end

    test "stores cause and type" do
      err = Error.network("TCP error", :econnrefused)
      assert err.type == :network
      assert err.cause == :econnrefused
      assert err.http_status == nil
    end
  end

  describe "validation/2" do
    test "never retryable, http_status 400" do
      err = Error.validation("pan", "must be 10 chars")
      refute err.retryable
      assert err.http_status == 400
      assert err.type == :validation
      assert err.field == "pan"
    end
  end

  describe "decode/2" do
    test "never retryable, type is :decode" do
      err = Error.decode("bad JSON")
      refute err.retryable
      assert err.type == :decode
    end
  end

  describe "message/1" do
    test "includes type, message, status, trace_id" do
      err = Error.api(404, "NOT_FOUND", "resource not found", "trace-xyz")
      msg = Error.message(err)
      assert msg =~ "api"
      assert msg =~ "resource not found"
      assert msg =~ "404"
      assert msg =~ "trace-xyz"
    end

    test "includes field for validation errors" do
      err = Error.validation("pan", "must be 10 chars")
      assert Error.message(err) =~ "pan"
    end

    test "omits status line when http_status is nil" do
      err = Error.network("TCP refused")
      refute Error.message(err) =~ "HTTP"
    end

    test "omits trace_id line when nil" do
      err = Error.network("TCP refused")
      refute Error.message(err) =~ "traceId"
    end
  end

  describe "retryable?/1" do
    test "returns struct retryable field" do
      assert Error.retryable?(Error.network("fail"))
      refute Error.retryable?(Error.validation("f", "m"))
    end
  end

  describe "trace_id/1" do
    test "returns nil when not set" do
      assert Error.trace_id(Error.network("fail")) == nil
    end

    test "returns the trace_id when set" do
      assert Error.trace_id(Error.api(500, "E", "m", "t1")) == "t1"
    end
  end
end
