# frozen_string_literal: true

require "json"
require "time"

module LettermintRuby
  module Webhook
    Event = Data.define(:id, :type, :timestamp, :sandbox, :context, :data)

    # A verified Lettermint webhook event.
    #
    #   event.type          # => "message.hard_bounced"
    #   event.status        # => :hard_bounce
    #   event.message_id    # => "f47ac10b-..."
    #   event.metadata      # => { "candidate_uuid" => "..." }
    #
    # Store event.id to skip events you already processed: Lettermint retries deliveries.
    class Event
      # Delivery status per message event. Names follow the statuses apps knew from Postmark,
      # e.g. a soft bounce is :transient.
      STATUSES = {
        "message.sent" => :sent,
        "message.delivered" => :delivered,
        "message.soft_bounced" => :transient,
        "message.hard_bounced" => :hard_bounce,
        "message.spam_complaint" => :spam_complaint,
        "message.unsubscribed" => :unsubscribed,
        "message.suppressed" => :suppressed,
        "message.failed" => :failed,
        "message.policy_rejected" => :policy_rejected,
        "message.opened" => :opened,
        "message.clicked" => :clicked
      }.freeze

      INTERNAL_TAG = "__lettermint_tag"

      def self.parse(body)
        payload = JSON.parse(body, symbolize_names: true)
        raise WebhookVerificationError, :payload_invalid unless payload.is_a?(Hash) && payload[:event]

        new(
          id: payload[:id],
          type: payload[:event],
          timestamp: payload[:timestamp] && Time.iso8601(payload[:timestamp]),
          sandbox: payload[:sandbox] == true,
          context: payload[:context] || {},
          data: payload[:data] || {}
        )
      rescue JSON::ParserError, ArgumentError
        raise WebhookVerificationError, :payload_invalid
      end

      def message_event? = type.start_with?("message.")

      def suppression_event? = type.start_with?("suppression.")

      def test? = type == "webhook.test"

      # Normalised delivery status, or nil for events without one (scheduling, inbound).
      def status = STATUSES[type]

      def message_id = data[:message_id]

      def recipient = data[:recipient]

      def metadata = (data[:metadata] || {}).transform_keys(&:to_s)

      def tag = data[:tag]

      # Structured tags as a Hash, without Lettermint's internal copy of the single tag.
      def tags
        Array(data[:tags]).reject { |tag| tag[:name] == INTERNAL_TAG }.to_h { |tag| [tag[:name], tag[:value]] }
      end

      # For suppression.* and message.suppressed events.
      def suppression_id = data[:suppression_id]

      # The suppressed address or domain of a suppression.* event.
      def suppressed_value = data[:value]

      # :hard_bounce, :spam_complaint, :unsubscribe, :manual, ... for suppression events and
      # message.suppressed.
      def reason = data[:reason]&.to_sym
    end
  end
end
