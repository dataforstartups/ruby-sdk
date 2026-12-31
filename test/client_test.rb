# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "time"

require "dataforstartups"

class ClientTest < Minitest::Test
  SECRET_TOKEN = "dfs_live_super_secret_token_987654321"

  def with_env(overrides)
    keys = DataForStartups::Client::TOKEN_ENV_VARS | overrides.keys
    previous = {}
    keys.each do |key|
      previous[key] = ENV.key?(key) ? ENV[key] : :__missing__
      ENV.delete(key)
    end
    overrides.each { |key, value| ENV[key] = value unless value.nil? }
    yield
  ensure
    previous.each do |key, value|
      if value == :__missing__
        ENV.delete(key)
      else
        ENV[key] = value
      end
    end
  end

  def json_response(payload, status: 200, headers: {})
    {
      status: status,
      headers: { "content-type" => "application/json" }.merge(headers),
      body: JSON.generate(payload)
    }
  end

  def test_default_base_url_and_authorization_header
    captured = []
    adapter = lambda do |method:, url:, headers:, body:|
      captured << { method: method, url: url, headers: headers, body: body }
      json_response(
        {
          "datasets" => [
            { "id" => "startup-directories", "schema_family" => "directory" },
            { "id" => "mcp-directories", "schema_family" => "directory" },
            { "id" => "design-directories", "schema_family" => "directory" },
            { "id" => "mac-app-directories", "schema_family" => "directory" },
            { "id" => "x-launches", "schema_family" => "x_launch" },
            { "id" => "startup-credits", "schema_family" => "perk" },
            { "id" => "oss-perks", "schema_family" => "perk" },
            { "id" => "moon-bases", "schema_family" => "moon_base", "access" => "invite_only" }
          ]
        }
      )
    end

    client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)
    datasets = client.list_datasets

    assert_equal 8, datasets.length
    assert_equal({ "id" => "moon-bases", "schema_family" => "moon_base", "access" => "invite_only" }, datasets.last)
    assert_equal "startup-directories", datasets.first["id"]
    assert_equal 1, captured.length
    assert_equal :get, captured.first[:method]
    assert_equal "https://api.dataforstartups.io/v1/datasets", captured.first[:url]
    assert_equal "Bearer #{SECRET_TOKEN}", captured.first[:headers]["Authorization"]
    assert_equal "dataforstartups-ruby/#{DataForStartups::VERSION}", captured.first[:headers]["User-Agent"]
  end

  def test_token_resolution_from_api_key_and_env_vars
    seen_auth = []
    adapter = lambda do |method:, url:, headers:, body:|
      seen_auth << headers["Authorization"]
      json_response({ "datasets" => [] })
    end

    with_env("DATAFORSTARTUPS_API_KEY" => "env_api_key", "DFS_TOKEN" => "env_dfs", "DATAFORSTARTUPS_TOKEN" => "env_token") do
      DataForStartups::Client.new(api_key: "explicit_api_key", http_adapter: adapter).list_datasets
      DataForStartups::Client.new(http_adapter: adapter).list_datasets
    end

    with_env("DFS_TOKEN" => "env_dfs", "DATAFORSTARTUPS_TOKEN" => "env_token") do
      DataForStartups::Client.new(http_adapter: adapter).list_datasets
    end

    with_env("DATAFORSTARTUPS_TOKEN" => "env_token") do
      DataForStartups::Client.new(http_adapter: adapter).list_datasets
    end

    assert_equal(
      [
        "Bearer explicit_api_key",
        "Bearer env_api_key",
        "Bearer env_dfs",
        "Bearer env_token"
      ],
      seen_auth
    )
  end

  def test_describe_dataset_and_query_directories
    requests = []
    adapter = lambda do |method:, url:, headers:, body:|
      requests << { method: method, url: url, headers: headers, body: body }
      if method == :get
        json_response(
          {
            "dataset" => "mcp-directories",
            "title" => "MCP Directories",
            "schema_family" => "directory",
            "fields" => [{ "name" => "cost", "type" => "enum", "values" => %w[free paid] }]
          }
        )
      else
        json_response({ "rows" => [{ "id" => "dir-1" }], "next_cursor" => nil })
      end
    end

    client = DataForStartups::Client.new(token: SECRET_TOKEN, base_url: "https://example.test/", http_adapter: adapter)
    schema = client.describe_dataset("mcp-directories")
    assert_equal "mcp-directories", schema["dataset"]

    res = client.query_directories(filters: { cost: "free" }, sort: "last_verified", limit: 10)
    assert_equal [{ "id" => "dir-1" }], res["rows"]
    assert_nil res["next_cursor"]

    assert_equal "https://example.test/v1/datasets/mcp-directories", requests[0][:url]
    assert_equal "https://example.test/v1/datasets/startup-directories/query", requests[1][:url]
    assert_equal(
      { "filters" => { "cost" => "free" }, "sort" => "last_verified", "limit" => 10 },
      JSON.parse(requests[1][:body])
    )
  end

  def test_empty_page_query_and_pagination
    calls = 0
    adapter = lambda do |method:, url:, headers:, body:|
      calls += 1
      json_response({ "rows" => [], "next_cursor" => nil })
    end

    client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)
    page = client.query_dataset("x-launches")
    assert_equal [], page["rows"]
    assert_nil page["next_cursor"]

    rows = client.each_query_row("x-launches").to_a
    assert_equal [], rows
    assert_equal 2, calls
  end

  def test_multipage_cursor_pagination_continues_through_empty_page_with_next_cursor
    cursors_sent = []
    pages = [
      { "rows" => [{ "id" => "row-1" }], "next_cursor" => "cursor-2" },
      { "rows" => [], "next_cursor" => "cursor-3" },
      { "rows" => [{ "id" => "row-2" }, { "id" => "row-3" }], "next_cursor" => nil }
    ]

    adapter = lambda do |method:, url:, headers:, body:|
      parsed = JSON.parse(body)
      cursors_sent << parsed["cursor"]
      json_response(pages.shift)
    end

    client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)
    enumerator = client.each_query_row("startup-credits", filters: { status: "live" }, limit: 2)
    assert_kind_of Enumerator, enumerator

    collected = enumerator.to_a
    assert_equal %w[row-1 row-2 row-3], collected.map { |r| r["id"] }
    assert_equal [nil, "cursor-2", "cursor-3"], cursors_sent
  end

  def test_multipage_cursor_pagination_stops_when_next_cursor_repeats_previous_cursor
    calls = 0
    adapter = lambda do |method:, url:, headers:, body:|
      calls += 1
      if calls == 1
        json_response({ "rows" => [{ "id" => "row-1" }], "next_cursor" => "stuck-cursor" })
      else
        json_response({ "rows" => [{ "id" => "row-2" }], "next_cursor" => "stuck-cursor" })
      end
    end

    client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)
    collected = []
    client.each_query_row("oss-perks") { |row| collected << row["id"] }

    assert_equal %w[row-1 row-2], collected
    assert_equal 2, calls
  end

  def test_authentication_errors_401_and_403_never_leak_token_or_authorization_header
    [
      [401, "unauthorized", "Invalid token #{SECRET_TOKEN} in Authorization: Bearer #{SECRET_TOKEN}"],
      [403, "insufficient_scope", "Token #{SECRET_TOKEN} lacks datasets:export scope"]
    ].each do |status, code, server_message|
      adapter = lambda do |method:, url:, headers:, body:|
        json_response({ "error" => code, "message" => server_message }, status: status)
      end

      client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)
      refute_includes client.inspect, SECRET_TOKEN

      error = assert_raises(DataForStartups::AuthenticationError) do
        client.list_datasets
      end

      assert_equal status, error.status
      assert_equal code, error.code
      refute_includes error.message, SECRET_TOKEN
      refute_includes error.to_s, SECRET_TOKEN
      refute_includes error.inspect, SECRET_TOKEN
      error.instance_variables.each do |ivar|
        refute_includes error.instance_variable_get(ivar).to_s, SECRET_TOKEN
      end
    end
  end

  def test_payment_required_402_exposes_checkout_url
    checkout = "https://checkout.dodopayments.com/session/abc123"
    adapter = lambda do |method:, url:, headers:, body:|
      json_response(
        {
          "error" => "payment_required",
          "message" => "Free plan 25-row limit reached.",
          "checkout_url" => checkout
        },
        status: 402
      )
    end

    client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)
    error = assert_raises(DataForStartups::PaymentRequiredError) do
      client.query_dataset("startup-directories", limit: 50)
    end

    assert_equal 402, error.status
    assert_equal "payment_required", error.code
    assert_equal checkout, error.checkout_url
    assert_includes error.message, "25-row limit"
  end

  def test_402_keeps_the_code_message_and_reset_time_of_the_api
    body = {
      "error" => "row_limit_reached",
      "message" => "You used the 300 rows of this month.",
      "resets_at" => "2027-01-01T00:00:00.000Z"
    }
    [body, body.merge("error" => "seat_limit_reached")].each do |payload|
      adapter = ->(**) { json_response(payload, status: 402) }
      client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)
      error = assert_raises(DataForStartups::PaymentRequiredError) { client.query_dataset("moon-bases") }

      assert_equal payload["error"], error.code
      assert_equal "You used the 300 rows of this month.", error.message
      assert_equal "2027-01-01T00:00:00.000Z", error.resets_at
      assert_nil error.checkout_url
    end
  end

  def test_rows_are_yielded_before_a_later_page_fails
    adapter = lambda do |method:, url:, headers:, body:|
      if JSON.parse(body)["cursor"]
        json_response({ "error" => "row_limit_reached", "message" => "No rows left." }, status: 402)
      else
        json_response({ "rows" => [{ "id" => "row-1" }, { "id" => "row-2" }], "next_cursor" => "cursor-2" })
      end
    end
    client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)

    rows = []
    error = assert_raises(DataForStartups::PaymentRequiredError) do
      client.each_query_row(DataForStartups::Datasets::ANGEL_INVESTORS) { |row| rows << row["id"] }
    end
    assert_equal "row_limit_reached", error.code
    assert_equal %w[row-1 row-2], rows
  end

  def test_400_invalid_request_and_404_not_found
    adapter_400 = lambda do |method:, url:, headers:, body:|
      json_response({ "error" => "invalid_filter", "message" => "Unknown filter key: foo" }, status: 400)
    end
    client_400 = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter_400)
    err_400 = assert_raises(DataForStartups::InvalidRequestError) do
      client_400.query_dataset("startup-directories", filters: { foo: "bar" })
    end
    assert_equal 400, err_400.status
    assert_equal "invalid_filter", err_400.code

    adapter_404 = lambda do |method:, url:, headers:, body:|
      json_response({ "error" => "not_found", "message" => "Dataset not found" }, status: 404)
    end
    client_404 = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter_404)
    err_404 = assert_raises(DataForStartups::NotFoundError) do
      client_404.describe_dataset("does-not-exist")
    end
    assert_equal 404, err_404.status
    assert_equal "not_found", err_404.code
  end

  def test_retry_after_delta_seconds_retries_on_safe_reads
    attempts = 0
    sleeps = []
    adapter = lambda do |method:, url:, headers:, body:|
      attempts += 1
      if attempts == 1
        json_response(
          { "error" => "rate_limited", "message" => "Too many requests" },
          status: 429,
          headers: { "Retry-After" => "2" }
        )
      elsif attempts == 2
        json_response({ "error" => "upstream", "message" => "Bad gateway" }, status: 503)
      else
        json_response({ "rows" => [{ "id" => "ok" }], "next_cursor" => nil })
      end
    end

    client = DataForStartups::Client.new(
      token: SECRET_TOKEN,
      max_retries: 2,
      max_retry_delay: 10,
      http_adapter: adapter,
      sleeper: ->(s) { sleeps << s }
    )

    result = client.query_dataset("startup-directories")
    assert_equal [{ "id" => "ok" }], result["rows"]
    assert_equal 3, attempts
    assert_equal [2.0, 1.0], sleeps
  end

  def test_retry_after_http_date_is_parsed_on_429
    attempts = 0
    sleeps = []
    future_http_date = (Time.now.utc + 3).httpdate

    adapter = lambda do |method:, url:, headers:, body:|
      attempts += 1
      if attempts == 1
        json_response(
          { "error" => "rate_limited", "message" => "Slow down" },
          status: 429,
          headers: { "Retry-After" => future_http_date }
        )
      else
        json_response({ "email_otp" => true, "google" => true, "github" => true })
      end
    end

    client = DataForStartups::Client.new(
      token: SECRET_TOKEN,
      max_retries: 2,
      max_retry_delay: 10,
      http_adapter: adapter,
      sleeper: ->(s) { sleeps << s }
    )

    providers = client.get_auth_providers
    assert_equal true, providers["github"]
    assert_equal 2, attempts
    assert_equal 1, sleeps.length
    assert_operator sleeps.first, :>=, 0.0
    assert_operator sleeps.first, :<=, 5.0
  end

  def test_fail_fast_when_retry_after_exceeds_max_retry_delay
    attempts = 0
    sleeps = []
    adapter = lambda do |method:, url:, headers:, body:|
      attempts += 1
      json_response(
        { "error" => "rate_limited", "message" => "Quota exceeded" },
        status: 429,
        headers: { "Retry-After" => "30" }
      )
    end

    client = DataForStartups::Client.new(
      token: SECRET_TOKEN,
      max_retries: 2,
      max_retry_delay: 10,
      http_adapter: adapter,
      sleeper: ->(s) { sleeps << s }
    )

    error = assert_raises(DataForStartups::RateLimitError) do
      client.list_datasets
    end

    assert_equal 429, error.status
    assert_equal 30.0, error.retry_after_seconds
    assert_equal 1, attempts
    assert_empty sleeps
  end

  def test_export_dataset_never_retries_automatically
    [429, 503].each do |status|
      attempts = 0
      sleeps = []
      adapter = lambda do |method:, url:, headers:, body:|
        attempts += 1
        json_response(
          { "error" => "temporary", "message" => "Try later" },
          status: status,
          headers: { "Retry-After" => "1" }
        )
      end

      client = DataForStartups::Client.new(
        token: SECRET_TOKEN,
        max_retries: 3,
        max_retry_delay: 10,
        http_adapter: adapter,
        sleeper: ->(s) { sleeps << s }
      )

      expected_error = status == 429 ? DataForStartups::RateLimitError : DataForStartups::Error
      assert_raises(expected_error) do
        client.export_dataset("startup-directories", format: "csv", filters: { cost: "free" })
      end

      assert_equal 1, attempts
      assert_empty sleeps
    end
  end

  def test_export_dataset_and_download_export_and_get_auth_providers
    captured = []
    adapter = lambda do |method:, url:, headers:, body:|
      captured << { method: method, url: url, headers: headers, body: body }
      case url
      when %r{/v1/datasets/startup-directories/export\z}
        json_response(
          {
            "url" => "https://api.dataforstartups.io/v1/exports/exp-123",
            "expires_at" => "2026-12-23T02:00:00.000Z"
          }
        )
      when %r{/v1/exports/exp-123\z}
        { status: 200, headers: { "content-type" => "text/csv" }, body: "id,name\n1,Product Hunt\n" }
      when %r{/v1/auth/providers\z}
        json_response({ "email_otp" => true, "google" => true, "github" => false })
      end
    end

    client = DataForStartups::Client.new(token: SECRET_TOKEN, http_adapter: adapter)

    export = client.export_dataset("startup-directories", format: "csv", filters: { cost: "free" })
    assert_equal "https://api.dataforstartups.io/v1/exports/exp-123", export["url"]
    assert_equal "Bearer #{SECRET_TOKEN}", captured[0][:headers]["Authorization"]
    assert_equal({ "format" => "csv", "filters" => { "cost" => "free" } }, JSON.parse(captured[0][:body]))

    csv_by_id = client.download_export("exp-123")
    assert_equal "id,name\n1,Product Hunt\n", csv_by_id
    assert_nil captured[1][:headers]["Authorization"]

    csv_by_url = client.download_export(export["url"])
    assert_equal "id,name\n1,Product Hunt\n", csv_by_url
    assert_nil captured[2][:headers]["Authorization"]

    providers = client.get_auth_providers
    assert_equal({ "email_otp" => true, "google" => true, "github" => false }, providers)
    assert_nil captured[3][:headers]["Authorization"]
  end
end
