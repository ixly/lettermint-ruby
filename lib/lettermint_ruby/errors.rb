# frozen_string_literal: true

module LettermintRuby
  # Base class for every error this gem raises.
  #
  # `partial_results` is set by SendingClient#send_batch (and DeliveryMethod#deliver_batch!) when a
  # request after the first one fails: the SendResults of the requests that did succeed, in order.
  # Empty otherwise.
  class Error < StandardError
    attr_writer :partial_results

    def partial_results = @partial_results || []

    def retryable? = false
  end

  # The message can't be sent as is; raised before calling the API.
  # `field` names the offending field (:from, :to, :cc, :bcc, :reply_to) when there is one.
  class InvalidMessageError < Error
    attr_reader :field

    def initialize(message = nil, field: nil)
      @field = field
      super(message)
    end
  end

  # A setting such as an API token is missing.
  class ConfigurationError < Error; end

  # The request didn't reach Lettermint or got no answer.
  class ConnectionError < Error
    def retryable? = true
  end

  class TimeoutError < ConnectionError; end

  # Lettermint answered with a success status, but the body can't be read
  # (invalid JSON, or a field the gem needs is missing).
  class ResponseError < Error
    attr_reader :status, :body

    def initialize(message = nil, status: nil, body: nil)
      @status = status
      @body = body
      super(message || "Unexpected response from Lettermint")
    end
  end

  # Lettermint answered with an error status.
  #
  # `code` is Lettermint's machine-readable error code (e.g. "VALIDATION_ERROR"),
  # `details` its extra context, `field_errors` the per-field validation messages and
  # `retry_after` the seconds from a Retry-After header (429 and 503), if any.
  class ApiError < Error
    attr_reader :status, :code, :details, :field_errors, :body, :retry_after

    def initialize(message = nil, status:, code: nil, details: nil, field_errors: {}, body: nil, retry_after: nil)
      @status = status
      @code = code
      @details = details
      @field_errors = field_errors
      @body = body
      @retry_after = retry_after
      super(message || "Lettermint API error (HTTP #{status})")
    end
  end

  # HTTP 401 or 403: the token is missing, invalid or lacks the permission.
  class AuthenticationError < ApiError; end

  # HTTP 404
  class NotFoundError < ApiError; end

  # HTTP 409, e.g. IDEMPOTENCY_CONFLICT when an idempotency key was used for another request.
  #
  # When the conflict is a request with the same key that is still in progress (e.g. after a
  # timeout and a retry), the error is retryable: the retry gets the first request's answer.
  class ConflictError < ApiError
    IN_PROGRESS_REASONS = %w[concurrent_idempotent_requests].freeze

    def idempotency_in_progress?
      reason = details["reason"] if details.is_a?(Hash)
      [code, reason].compact.any? { |value| IN_PROGRESS_REASONS.include?(value.to_s.downcase) }
    end

    def retryable? = idempotency_in_progress?
  end

  # HTTP 410: the message content is past its retention period.
  class GoneError < ApiError; end

  # HTTP 413: the request is larger than Lettermint accepts.
  class PayloadTooLargeError < ApiError; end

  # HTTP 422: the request didn't pass validation; see field_errors.
  class ValidationError < ApiError
    RECIPIENT_FIELD = /\A(to|cc|bcc)\b/

    # True when one of the field errors is about a recipient (to, cc or bcc, e.g. "to.0").
    def recipient_error?
      field_errors.keys.any? { |key| key.to_s.match?(RECIPIENT_FIELD) }
    end
  end

  # HTTP 429: too many requests; retry after `retry_after` seconds.
  class RateLimitError < ApiError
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
