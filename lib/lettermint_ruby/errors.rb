# frozen_string_literal: true

module LettermintRuby
  # Base class for every error this gem raises.
  class Error < StandardError
    def retryable? = false
  end

  # The message can't be sent as is; raised before calling the API.
  class InvalidMessageError < Error; end

  # A setting such as an API token is missing.
  class ConfigurationError < Error; end

  # The request didn't reach Lettermint or got no answer.
  class ConnectionError < Error
    def retryable? = true
  end

  class TimeoutError < ConnectionError; end

  # Lettermint answered with an error status.
  #
  # `code` is Lettermint's machine-readable error code (e.g. "VALIDATION_ERROR"),
  # `details` its extra context and `field_errors` the per-field validation messages.
  class ApiError < Error
    attr_reader :status, :code, :details, :field_errors, :body

    def initialize(message = nil, status:, code: nil, details: nil, field_errors: {}, body: nil)
      @status = status
      @code = code
      @details = details
      @field_errors = field_errors
      @body = body
      super(message || "Lettermint API error (HTTP #{status})")
    end
  end

  # HTTP 401 or 403: the token is missing, invalid or lacks the permission.
  class AuthenticationError < ApiError; end

  # HTTP 404
  class NotFoundError < ApiError; end

  # HTTP 409, e.g. IDEMPOTENCY_CONFLICT when an idempotency key was used for another request.
  class ConflictError < ApiError; end

  # HTTP 410: the message content is past its retention period.
  class GoneError < ApiError; end

  # HTTP 413: the request is larger than Lettermint accepts.
  class PayloadTooLargeError < ApiError; end

  # HTTP 422: the request didn't pass validation; see field_errors.
  class ValidationError < ApiError; end

  # HTTP 429: too many requests; retry after `retry_after` seconds.
  class RateLimitError < ApiError
    attr_reader :retry_after

    def initialize(message = nil, retry_after: nil, **)
      @retry_after = retry_after
      super(message, **)
    end

    def retryable? = true
  end

  # HTTP 5xx: a problem at Lettermint; safe to retry.
  class ServerError < ApiError
    def retryable? = true
  end

  # A webhook delivery failed verification. `reason` matches the official Lettermint SDKs:
  # :signature_header_missing, :signature_header_malformed, :delivery_header_missing,
  # :delivery_timestamp_mismatch, :timestamp_out_of_tolerance, :signature_mismatch,
  # :body_invalid or :payload_invalid.
  class WebhookVerificationError < Error
    attr_reader :reason

    def initialize(reason, message = nil)
      @reason = reason
      super(message || "Webhook verification failed: #{reason}")
    end
  end
end
