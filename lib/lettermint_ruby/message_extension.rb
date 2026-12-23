# frozen_string_literal: true

module LettermintRuby
  # Adds Lettermint fields to Mail::Message (prepended when the gem loads).
  #
  #   message.metadata["candidate_uuid"] = candidate.uuid   # stored with the email, returned in webhooks
  #   message.tags["candidate_uuid"] = candidate.uuid       # filterable in the Team API
  #   message["route"] = "broadcast"                        # or message["message_stream"] with a route mapping
  #   message["tag"] = "invite"
  #
  # After delivery, lettermint_message_id holds Lettermint's message id; it's also set in the
  # X-LM-Message-Id header, like Postmark's X-PM-Message-Id.
  #
  # To choose the idempotency key yourself (so a job that runs twice doesn't send twice), set
  # lettermint_idempotency_key or the X-Lettermint-Idempotency-Key header; the header isn't sent
  # along with the email.
  module MessageExtension
    IDEMPOTENCY_KEY_HEADER = "X-Lettermint-Idempotency-Key"
    MESSAGE_ID_HEADER = "X-LM-Message-Id"

    attr_accessor :lettermint_idempotency_key, :lettermint_response
    attr_writer :metadata, :tags

    def metadata
      @metadata ||= {}
    end

    def tags
      @tags ||= {}
    end

    def lettermint_message_id
      lettermint_response&.message_id
    end

    def lettermint_delivered?
      !lettermint_message_id.nil?
    end
  end
end
