# frozen_string_literal: true

module DataForStartups
  class Error < StandardError
    attr_reader :status, :code

    def initialize(message = nil, status: nil, code: nil)
      @status = status
      @code = code
      super(message || default_message)
    end

    def inspect
      parts = ["#<#{self.class.name}: #{message}"]
      parts << " status=#{status.inspect}" unless status.nil?
      parts << " code=#{code.inspect}" unless code.nil?
      parts << ">"
      parts.join
    end

    private

    def default_message
      return "HTTP #{status} (#{code})" if status && code
      return "HTTP #{status}" if status

      "DataForStartups API error"
    end
  end

  class AuthenticationError < Error
  end

  # HTTP 402. #code is what the API sent:
  # - "payment_required": the Free plan does not include this.
  # - "row_limit_reached": the rows of this month are used up, or an export has more rows
  #   than are left. #resets_at says when new ones come.
  class PaymentRequiredError < Error
    # Where to upgrade. Nil when a bigger plan does not help.
    attr_reader :checkout_url
    # ISO 8601 string, or nil when the API did not send it.
    attr_reader :resets_at

    def initialize(message = nil, status: 402, code: nil, checkout_url: nil, resets_at: nil)
      @checkout_url = checkout_url
      @resets_at = resets_at
      super(message, status: status, code: code)
    end

    def inspect
      parts = ["#<#{self.class.name}: #{message}"]
      parts << " status=#{status.inspect}" unless status.nil?
      parts << " code=#{code.inspect}" unless code.nil?
      parts << " checkout_url=#{checkout_url.inspect}" unless checkout_url.nil?
      parts << " resets_at=#{resets_at.inspect}" unless resets_at.nil?
      parts << ">"
      parts.join
    end
  end

  class RateLimitError < Error
    attr_reader :retry_after_seconds

    def initialize(message = nil, status: 429, code: "rate_limited", retry_after_seconds: nil)
      @retry_after_seconds = retry_after_seconds
      super(message, status: status, code: code)
    end

    def inspect
      parts = ["#<#{self.class.name}: #{message}"]
      parts << " status=#{status.inspect}" unless status.nil?
      parts << " code=#{code.inspect}" unless code.nil?
      parts << " retry_after_seconds=#{retry_after_seconds.inspect}" unless retry_after_seconds.nil?
      parts << ">"
      parts.join
    end
  end

  class NotFoundError < Error
  end

  class InvalidRequestError < Error
  end
end
