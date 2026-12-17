# frozen_string_literal: true

RSpec.describe LettermintRuby::Webhook::Event do
  # Payloads follow the examples in https://lettermint.co/docs/platform/webhooks/events
  let(:hard_bounce) do
    {
      id: "123e4567-e89b-12d3-a456-426614174000",
      event: "message.hard_bounced",
      timestamp: "2025-08-08T20:15:30.000000Z",
      data: {
        message_id: "f47ac10b-58cc-4372-a567-0e02b2c3d479",
        recipient: "user@example.com",
        response: { status_code: 550, enhanced_status_code: "5.1.1" },
        metadata: { candidate_uuid: "cand-1" },
        tag: "marketing",
        tags: [{ name: "__lettermint_tag", value: "marketing" }, { name: "candidate_uuid", value: "cand-1" }]
      }
    }
  end

  let(:suppression_added) do
    {
      id: "6f9475b4-487e-4a6e-b79f-983fd7b02ed8",
      event: "suppression.added",
      timestamp: "2026-07-29T08:15:30.000000Z",
      context: { scope: "team", team_id: "9f4e3d2c", project_id: nil, route_id: nil },
      data: { suppression_id: "1d74d4c9", type: "email", value: "suppressed@example.com", reason: "hard_bounce",
              applies_to: "all" }
    }
  end

  it "exposes a message event" do
    event = described_class.parse(JSON.generate(hard_bounce))

    expect(event).to have_attributes(
      type: "message.hard_bounced", status: :hard_bounce, message_id: "f47ac10b-58cc-4372-a567-0e02b2c3d479",
      recipient: "user@example.com", metadata: { "candidate_uuid" => "cand-1" },
      tag: "marketing", tags: { "candidate_uuid" => "cand-1" }, message_event?: true,
      timestamp: Time.utc(2025, 8, 8, 20, 15, 30)
    )
  end

  it "exposes a suppression event" do
    event = described_class.parse(JSON.generate(suppression_added))

    expect(event).to have_attributes(
      suppression_event?: true, status: nil, suppression_id: "1d74d4c9",
      suppressed_value: "suppressed@example.com", reason: :hard_bounce, context: include(scope: "team")
    )
  end

  it "maps a soft bounce to :transient" do
    event = described_class.parse(JSON.generate(hard_bounce.merge(event: "message.soft_bounced")))

    expect(event.status).to eq(:transient)
  end
end
