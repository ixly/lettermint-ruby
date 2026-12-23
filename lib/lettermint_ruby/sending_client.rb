# frozen_string_literal: true

require "securerandom"

module LettermintRuby
  # Sending API client (POST /send and /send/batch), authenticated with a Project API token.
  #
  #   client = LettermintRuby.sending_client
  #   result = client.send_email(from: "App <app@example.com>", to: ["jane@example.com"],
  #                              subject: "Hello", html: "<p>Hi Jane</p>")
  #   result.message_id
  #
  # Every send carries an Idempotency-Key (a random one unless given), so retries are safe.
  class SendingClient
    BATCH_SIZE = 500

    def initialize(config = LettermintRuby.configuration, http: nil)
      token = config.project_token
      raise ConfigurationError, "A Lettermint project token is required to send email" if blank?(token)

      @http = http || HttpClient.new(config, auth_headers: { "x-lettermint-token" => token })
    end

    def send_email(payload, idempotency_key: SecureRandom.uuid)
      SendResult.from_response(@http.post("/send", body: payload, idempotency_key:))
    end

    # Sends many emails in requests of 500. Every email carries its own :idempotency_key
    # (a random one unless given), so Lettermint never sends an email twice when a batch is retried.
    #
    # When a request fails, the error's partial_results holds the SendResults of the requests
    # before it (in order), so the caller knows which emails were accepted.
    def send_batch(payloads)
      payloads.each_slice(BATCH_SIZE).with_object([]) do |batch, results|
        results.concat(send_slice(batch))
      rescue Error => e
        e.partial_results = results
        raise
      end
    end

    private

    def send_slice(batch)
      items = batch.map { |payload| { idempotency_key: SecureRandom.uuid }.merge(payload) }
      responses = @http.post("/send/batch", body: items, retry_safe: true)
      raise ResponseError, "Lettermint answered a batch send without a list of results" unless responses.is_a?(Array)

      responses.map { |response| SendResult.from_response(response) }
    end

    def blank?(value) = value.nil? || value.to_s.strip.empty?
  end
end
