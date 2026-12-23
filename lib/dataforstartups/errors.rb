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

  class PaymentRequiredError < Error
    attr_reader :checkout_url

    def initialize(message = nil, status: 402, code: "payment_required", checkout_url: nil)
      @checkout_url = checkout_url
      super(message, status: status, code: code)
    end

    def inspect
      parts = ["#<#{self.class.name}: #{message}"]
      parts << " status=#{status.inspect}" unless status.nil?
      parts << " code=#{code.inspect}" unless code.nil?
      parts << " checkout_url=#{checkout_url.inspect}" unless checkout_url.nil?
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
