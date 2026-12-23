# frozen_string_literal: true

require "securerandom"

module LettermintRuby
  # Mail delivery method that sends through the Lettermint Sending API.
  #
  # Rails: config.action_mailer.delivery_method = :lettermint
  #        config.action_mailer.lettermint_settings = { project_token: ENV["LETTERMINT_PROJECT_TOKEN"] }
  # Mail:  Mail.defaults { delivery_method LettermintRuby::DeliveryMethod, project_token: "..." }
  #
  # Settings override the global configuration for this delivery method. Pass
  # return_response: true to make deliver! return the SendResult.
  class DeliveryMethod
    attr_reader :settings

    def initialize(settings = {})
      @settings = settings.to_h.transform_keys(&:to_sym)
    end

    def deliver!(message)
      assign_idempotency_key(message)
      payload = MailConverter.call(message, config)
      record(message, client.send_email(payload, idempotency_key: message.lettermint_idempotency_key))

      settings[:return_response] ? message.lettermint_response : self
    end

    # Sends several messages in batches of 500 and sets the message id on each of them.
    # When a later batch fails, the messages of the earlier batches still get their message id,
    # and the error's partial_results holds their SendResults.
    def deliver_batch!(messages)
      payloads = messages.map do |message|
        assign_idempotency_key(message)
        MailConverter.call(message, config).merge(idempotency_key: message.lettermint_idempotency_key)
      end

      client.send_batch(payloads).zip(messages).map { |result, message| record(message, result) }
    rescue Error => e
      e.partial_results.zip(messages).each { |result, message| record(message, result) }
      raise
    end

    def inspect = "#<#{self.class.name} settings=#{redacted_settings.inspect}>"

    private

    # An explicit key wins, then the X-Lettermint-Idempotency-Key header, then a random one.
    def assign_idempotency_key(message)
      header = message.header[MessageExtension::IDEMPOTENCY_KEY_HEADER]&.value.to_s.strip
      message.lettermint_idempotency_key ||= header.empty? ? SecureRandom.uuid : header
    end

    def redacted_settings
      settings.to_h do |name, value|
        [name, Configuration::SECRET_ATTRIBUTES.include?(name) && !value.nil? ? "[REDACTED]" : value]
      end
    end

    def record(message, result)
      message.lettermint_response = result
      message[MessageExtension::MESSAGE_ID_HEADER] = nil # Mail would add a second header otherwise
      message[MessageExtension::MESSAGE_ID_HEADER] = result.message_id
      result
    end

    def config
      @config ||= LettermintRuby.configuration.with(**settings.except(:return_response))
    end

    def client
      @client ||= SendingClient.new(config)
    end
  end
end
