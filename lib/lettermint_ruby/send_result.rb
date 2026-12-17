# frozen_string_literal: true

module LettermintRuby
  # Lettermint's answer to an accepted email: its message id and "pending" or "scheduled".
  SendResult = Data.define(:message_id, :status, :scheduled_at, :sandbox_result) do
    def self.from_response(response)
      new(
        message_id: response.fetch(:message_id),
        status: response.fetch(:status),
        scheduled_at: response[:scheduled_at],
        sandbox_result: response[:sandbox_result]
      )
    end

    def scheduled? = status == "scheduled"
  end
end
