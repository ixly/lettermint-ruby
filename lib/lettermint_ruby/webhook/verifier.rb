# frozen_string_literal: true

require "openssl"

module LettermintRuby
  module Webhook
    # Verifies a Lettermint webhook delivery and returns the event.
    #
    #   event = LettermintRuby::Webhook::Verifier.new.verify!(request.raw_post, request.headers)
    #
    # Checks, in the same way as the official Lettermint SDKs: X-Lettermint-Signature
    # ("t=<unix time>,v1=<hex HMAC-SHA256>") over "<t>.<raw body>" with the webhook's signing
    # secret, X-Lettermint-Delivery equal to t, and t within the tolerance (300 s by default).
    # Always pass the raw body: a re-serialized body differs from the signed bytes.
    class Verifier
      SIGNATURE_HEADER = "X-Lettermint-Signature"
      DELIVERY_HEADER = "X-Lettermint-Delivery"

      def initialize(secret: nil, tolerance: nil, clock: -> { Time.now.to_i })
        config = LettermintRuby.configuration
        @secret = secret || config.webhook_secret
        @tolerance = tolerance || config.webhook_tolerance
        @clock = clock
        raise ConfigurationError, "A Lettermint webhook signing secret is required" if @secret.to_s.empty?
      end

      def verify!(body, headers)
        raise WebhookVerificationError, :body_invalid unless body.is_a?(String)

        check_headers!(headers)

        timestamp, signatures = parse_signature(header(headers, SIGNATURE_HEADER))
        check_delivery!(header(headers, DELIVERY_HEADER), timestamp)
        check_tolerance!(timestamp)
        check_signature!(body, timestamp, signatures)

        Event.parse(body)
      end

      def inspect = "#<#{self.class.name} secret=[REDACTED] tolerance=#{@tolerance.inspect}>"

      def valid?(body, headers)
        verify!(body, headers)
        true
      rescue WebhookVerificationError
        false
      end

      private

      def check_headers!(headers)
        return if headers.respond_to?(:[])

        raise WebhookVerificationError.new(:signature_header_missing, "Webhook verification failed: no headers given")
      end

      # "t=1704067200,v1=3a5f..." => [1704067200, ["3a5f..."]]
      def parse_signature(value)
        raise WebhookVerificationError, :signature_header_missing if blank?(value)

        timestamp, signatures = signature_parts(value)
        valid = timestamp.match?(/\A\d+\z/) && signatures.any?
        raise WebhookVerificationError, :signature_header_malformed unless valid

        [timestamp.to_i, signatures]
      end

      def signature_parts(value)
        pairs = value.split(",").map { |part| part.strip.split("=", 2) }
        [pairs.assoc("t")&.last.to_s, pairs.filter_map { |key, digest| digest if key == "v1" }]
      end

      def check_delivery!(delivery, timestamp)
        raise WebhookVerificationError, :delivery_header_missing if blank?(delivery)
        raise WebhookVerificationError, :delivery_timestamp_mismatch unless delivery.strip == timestamp.to_s
      end

      def check_tolerance!(timestamp)
        return if (@clock.call - timestamp).abs <= @tolerance

        raise WebhookVerificationError, :timestamp_out_of_tolerance
      end

      def check_signature!(body, timestamp, signatures)
        expected = OpenSSL::HMAC.hexdigest("SHA256", @secret, "#{timestamp}.#{body}")
        return if signatures.any? { |signature| OpenSSL.secure_compare(expected, signature) }

        raise WebhookVerificationError, :signature_mismatch
      end

      # Accepts a Hash with any header case, ActionDispatch::Http::Headers or a Rack env.
      def header(headers, name)
        value = headers[name] || headers["HTTP_#{name.upcase.tr('-', '_')}"]
        value ||= headers.find { |key, _| key.to_s.casecmp?(name) }&.last if headers.respond_to?(:find)
        value&.to_s
      end

      def blank?(value) = value.nil? || value.strip.empty?
    end
  end
end
