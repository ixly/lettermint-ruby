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
      message.lettermint_idempotency_key ||= SecureRandom.uuid
      payload = MailConverter.call(message, config)
      record(message, client.send_email(payload, idempotency_key: message.lettermint_idempotency_key))

      settings[:return_response] ? message.lettermint_response : self
    end

    # Sends several messages in batches of 500 and sets the message id on each of them.
    def deliver_batch!(messages)
      payloads = messages.map do |message|
        message.lettermint_idempotency_key ||= SecureRandom.uuid
        MailConverter.call(message, config).merge(idempotency_key: message.lettermint_idempotency_key)
      end

      client.send_batch(payloads).zip(messages).map { |result, message| record(message, result) }
    end

    private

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
