# frozen_string_literal: true

require "json"
require "time"

module LettermintRuby
  # Turns a Lettermint error response into the matching ApiError.
  #
  # Lettermint returns three error shapes:
  #   {"error": {"code": "...", "message": "...", "details": ...}}
  #   {"message": "...", "errors": {"field": ["..."]}}
  #   {"message": "..."}
  class ErrorResponse
    ERROR_BY_STATUS = {
      401 => AuthenticationError,
      403 => AuthenticationError,
      404 => NotFoundError,
      409 => ConflictError,
      410 => GoneError,
      413 => PayloadTooLargeError,
      422 => ValidationError,
      429 => RateLimitError
    }.freeze

    def initialize(response)
      @status = response.status
      @headers = response.headers
      @body = response.body
    end

    def to_error
      error_class = ERROR_BY_STATUS.fetch(@status) { @status >= 500 ? ServerError : ApiError }
      error_class.new(message, status: @status, code:, details:, field_errors:, body: @body, retry_after:)
    end

    private

    def payload
      @payload ||= begin
        parsed = JSON.parse(@body.to_s)
        parsed.is_a?(Hash) ? parsed : {}
      rescue JSON::ParserError
        {}
      end
    end

    def error = payload["error"].is_a?(Hash) ? payload["error"] : {}

    def code = error["code"] || (payload["error"] if payload["error"].is_a?(String))

    def details = error["details"]

    def field_errors = payload["errors"].is_a?(Hash) ? payload["errors"] : {}

    def message
      text = error["message"] || payload["message"]
      text ? "#{text} (HTTP #{@status}#{", #{code}" if code})" : nil
    end

    # Retry-After is either a number of seconds or an HTTP date.
    def retry_after
      value = (@headers["Retry-After"] || @headers["retry-after"])&.to_s&.strip
      return if value.nil? || value.empty?

      Integer(value, exception: false) || seconds_until(value)
    end

    def seconds_until(http_date)
      [(Time.httpdate(http_date) - Time.now).ceil, 0].max
    rescue ArgumentError
      nil
    end
  end
end
