# frozen_string_literal: true

require "json"
require "net/http"
require "time"
require "uri"

require_relative "errors"
require_relative "version"

module DataForStartups
  class Client
    DEFAULT_BASE_URL = "https://api.dataforstartups.io"
    DEFAULT_MAX_RETRIES = 2
    DEFAULT_MAX_RETRY_DELAY = 10.0
    DEFAULT_OPEN_TIMEOUT = 10
    DEFAULT_READ_TIMEOUT = 30
    DEFAULT_DIRECTORY_DATASET = "startup-directories"

    TOKEN_ENV_VARS = %w[
      DATAFORSTARTUPS_API_KEY
      DFS_TOKEN
      DATAFORSTARTUPS_TOKEN
    ].freeze

    RETRYABLE_STATUS_CODES = [429, 502, 503, 504].freeze

    attr_reader :base_url, :max_retries, :max_retry_delay

    def initialize(
      token: nil,
      api_key: nil,
      base_url: DEFAULT_BASE_URL,
      max_retries: DEFAULT_MAX_RETRIES,
      max_retry_delay: DEFAULT_MAX_RETRY_DELAY,
      http_adapter: nil,
      sleeper: nil,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      read_timeout: DEFAULT_READ_TIMEOUT
    )
      @token = resolve_token(token, api_key)
      @base_url = normalize_base_url(base_url)
      @max_retries = Integer(max_retries)
      @max_retry_delay = Float(max_retry_delay)
      @http_adapter = http_adapter || method(:default_http_adapter)
      @sleeper = sleeper || ->(seconds) { sleep(seconds) }
      @open_timeout = open_timeout
      @read_timeout = read_timeout

      raise ArgumentError, "max_retries must be >= 0" if @max_retries.negative?
      raise ArgumentError, "max_retry_delay must be >= 0" if @max_retry_delay.negative?
    end

    def inspect
      token_state = @token ? '"[REDACTED]"' : "nil"
      "#<#{self.class.name} base_url=#{@base_url.inspect} token=#{token_state} " \
        "max_retries=#{@max_retries} max_retry_delay=#{@max_retry_delay}>"
    end

    def list_datasets
      data = request_json(:get, "/v1/datasets", retryable: true, authenticate: true)
      return data["datasets"] if data.is_a?(Hash) && data.key?("datasets")

      data
    end

    def describe_dataset(dataset)
      slug = encode_path_segment(dataset)
      request_json(:get, "/v1/datasets/#{slug}", retryable: true, authenticate: true)
    end

    # One page: { "rows" => [...], "next_cursor" => "..." or nil }. It also has
    # "preview_limited" => true when the Free plan sees only 25 rows of the dataset.
    #
    # A page can have fewer rows than the limit and still have a "next_cursor". That happens
    # when the rows of the month run out: the next call then raises PaymentRequiredError with
    # code "row_limit_reached".
    def query_dataset(dataset, filters: nil, sort: nil, limit: nil, cursor: nil)
      slug = encode_path_segment(dataset)
      payload = {}
      payload["filters"] = filters unless filters.nil?
      payload["sort"] = sort unless sort.nil?
      payload["limit"] = limit unless limit.nil?
      payload["cursor"] = cursor unless cursor.nil?

      request_json(
        :post,
        "/v1/datasets/#{slug}/query",
        body: payload,
        retryable: true,
        authenticate: true
      )
    end

    def query_directories(dataset = DEFAULT_DIRECTORY_DATASET, filters: nil, sort: nil, limit: nil, cursor: nil)
      query_dataset(dataset, filters: filters, sort: sort, limit: limit, cursor: cursor)
    end

    # Yields the rows of every page, and asks for a page only when the one before is done.
    # Rows count against the month, so take them in a block. If a later page fails, you have
    # them already. `each_query_row(...).to_a` drops them when it raises.
    def each_query_row(dataset, filters: nil, sort: nil, limit: nil, cursor: nil, &block)
      return enum_for(:each_query_row, dataset, filters: filters, sort: sort, limit: limit, cursor: cursor) unless block

      current_cursor = cursor

      loop do
        response = query_dataset(
          dataset,
          filters: filters,
          sort: sort,
          limit: limit,
          cursor: current_cursor
        )

        rows = response.is_a?(Hash) ? (response["rows"] || []) : []
        rows.each(&block)

        next_cursor = response.is_a?(Hash) ? response["next_cursor"] : nil
        break if next_cursor.nil?

        next_cursor_str = next_cursor.to_s
        break if next_cursor_str.empty? || next_cursor_str == current_cursor.to_s

        current_cursor = next_cursor_str
      end

      nil
    end

    # Makes a CSV or JSON file. The link in "url" works for 15 minutes and 3 downloads.
    # Exports need a paid plan, and every row in the file counts against the month.
    def export_dataset(dataset, format:, filters: nil)
      slug = encode_path_segment(dataset)
      payload = { "format" => format.to_s }
      payload["filters"] = filters unless filters.nil?

      request_json(
        :post,
        "/v1/datasets/#{slug}/export",
        body: payload,
        retryable: false,
        authenticate: true
      )
    end

    def download_export(export_id_or_url)
      target = export_id_or_url.to_s.strip
      raise ArgumentError, "export_id_or_url must not be empty" if target.empty?

      url = if target.start_with?("http://", "https://")
              target
            else
              "#{@base_url}/v1/exports/#{encode_path_segment(target)}"
            end

      response = perform_request(
        :get,
        url,
        headers: {
          "Accept" => "*/*",
          "User-Agent" => user_agent
        },
        body: nil,
        retryable: true
      )

      response[:body].to_s
    end

    def get_auth_providers
      request_json(:get, "/v1/auth/providers", retryable: true, authenticate: false)
    end

    private

    def resolve_token(token, api_key)
      candidates = [token, api_key] + TOKEN_ENV_VARS.map { |name| ENV[name] }
      candidates.each do |candidate|
        next if candidate.nil?

        stripped = candidate.to_s.strip
        return stripped unless stripped.empty?
      end
      nil
    end

    def normalize_base_url(base_url)
      url = base_url.to_s.strip
      raise ArgumentError, "base_url must not be empty" if url.empty?

      url.sub(%r{/+\z}, "")
    end

    def encode_path_segment(value)
      segment = value.to_s.strip
      raise ArgumentError, "path parameter must not be empty" if segment.empty?

      URI.encode_www_form_component(segment).gsub("+", "%20")
    end

    def user_agent
      "dataforstartups-ruby/#{VERSION}"
    end

    def request_json(method, path, body: nil, retryable:, authenticate:)
      url = "#{@base_url}#{path}"
      headers = {
        "Accept" => "application/json",
        "User-Agent" => user_agent
      }
      headers["Authorization"] = "Bearer #{@token}" if authenticate && @token

      encoded_body = nil
      unless body.nil?
        headers["Content-Type"] = "application/json"
        encoded_body = JSON.generate(body)
      end

      response = perform_request(
        method,
        url,
        headers: headers,
        body: encoded_body,
        retryable: retryable
      )

      raw_body = response[:body].to_s
      return {} if raw_body.strip.empty?

      JSON.parse(raw_body)
    rescue JSON::ParserError => e
      raise Error.new(
        sanitize_message("Invalid JSON response from API: #{e.message}"),
        status: response && response[:status]
      )
    end

    def perform_request(method, url, headers:, body:, retryable:)
      attempt = 0

      loop do
        raw_response = @http_adapter.call(
          method: method,
          url: url,
          headers: headers,
          body: body
        )
        response = normalize_response(raw_response)
        status = response[:status]

        return response if status >= 200 && status < 300

        if retryable && RETRYABLE_STATUS_CODES.include?(status)
          retry_after = parse_retry_after(response[:headers])

          if !retry_after.nil? && retry_after > @max_retry_delay
            raise build_error(response, retry_after_seconds: retry_after)
          end

          if attempt < @max_retries
            delay = if !retry_after.nil?
                      retry_after
                    else
                      backoff_delay(attempt)
                    end
            @sleeper.call(delay) if delay.positive?
            attempt += 1
            next
          end

          raise build_error(response, retry_after_seconds: retry_after)
        end

        raise build_error(response, retry_after_seconds: parse_retry_after(response[:headers]))
      end
    end

    def backoff_delay(attempt)
      delay = 0.5 * (2**attempt)
      delay > @max_retry_delay ? @max_retry_delay : delay
    end

    def normalize_response(raw)
      if raw.is_a?(Hash)
        status = raw[:status] || raw["status"]
        headers = raw[:headers] || raw["headers"] || {}
        body = raw[:body] || raw["body"] || ""
      else
        status = raw.respond_to?(:status) ? raw.status : raw.code
        headers = raw.respond_to?(:headers) ? raw.headers : {}
        body = raw.respond_to?(:body) ? raw.body : ""
      end

      {
        status: Integer(status),
        headers: normalize_headers(headers),
        body: body.nil? ? "" : body.to_s
      }
    end

    def normalize_headers(headers)
      return {} if headers.nil?

      normalized = {}
      headers.each do |key, value|
        val = value.is_a?(Array) ? value.first : value
        normalized[key.to_s.downcase] = val.to_s unless val.nil?
      end
      normalized
    end

    def parse_retry_after(headers)
      raw = headers["retry-after"]
      return nil if raw.nil?

      value = raw.to_s.strip
      return nil if value.empty?

      if /\A\d+(?:\.\d+)?\z/.match?(value)
        seconds = Float(value)
        return seconds.negative? ? 0.0 : seconds
      end

      begin
        parsed_time = Time.httpdate(value)
        delta = parsed_time - Time.now
        delta.negative? ? 0.0 : delta.to_f
      rescue ArgumentError
        nil
      end
    end

    def build_error(response, retry_after_seconds: nil)
      status = response[:status]
      payload = parse_error_payload(response[:body])
      code = payload["error"]
      raw_message = payload["message"] || "API request failed with HTTP #{status}"
      message = sanitize_message(raw_message)

      case status
      when 400
        InvalidRequestError.new(message, status: status, code: code || "invalid_request")
      when 401, 403
        AuthenticationError.new(message, status: status, code: code || (status == 401 ? "unauthorized" : "insufficient_scope"))
      when 402
        PaymentRequiredError.new(
          message,
          status: status,
          code: code,
          checkout_url: payload["checkout_url"],
          resets_at: payload["resets_at"]
        )
      when 404
        NotFoundError.new(message, status: status, code: code || "not_found")
      when 429
        RateLimitError.new(
          message,
          status: status,
          code: code || "rate_limited",
          retry_after_seconds: retry_after_seconds
        )
      else
        Error.new(message, status: status, code: code)
      end
    end

    def parse_error_payload(body)
      return {} if body.nil? || body.strip.empty?

      parsed = JSON.parse(body)
      parsed.is_a?(Hash) ? parsed : {}
    rescue JSON::ParserError
      {}
    end

    def sanitize_message(text)
      msg = text.to_s
      msg = msg.gsub(@token, "[REDACTED]") if @token && !@token.empty?
      msg.gsub(/Bearer\s+\S+/i, "Bearer [REDACTED]")
    end

    def default_http_adapter(method:, url:, headers:, body:)
      uri = URI.parse(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = @open_timeout
      http.read_timeout = @read_timeout

      request_class = case method.to_sym
                      when :get then Net::HTTP::Get
                      when :post then Net::HTTP::Post
                      when :put then Net::HTTP::Put
                      when :patch then Net::HTTP::Patch
                      when :delete then Net::HTTP::Delete
                      else raise ArgumentError, "Unsupported HTTP method: #{method}"
                      end

      req = request_class.new(uri.request_uri)
      headers.each { |k, v| req[k] = v }
      req.body = body unless body.nil?

      res = http.request(req)
      res_headers = {}
      res.each_header { |k, v| res_headers[k.downcase] = v }

      {
        status: res.code.to_i,
        headers: res_headers,
        body: res.body.to_s
      }
    end
  end
end
