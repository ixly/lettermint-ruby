# frozen_string_literal: true

RSpec.describe LettermintRuby::DeliveryMethod do
  subject(:delivery_method) { described_class.new(project_token: "lm_settings_token") }

  let(:message) do
    Mail.new do
      from "noreply@example.com"
      to "jane@example.com"
      subject "Hi"
      body "Hello"
    end
  end

  before do
    stub_request(:post,
                 api_url("/send")).to_return(json_response({ message_id: "msg-1", status: "pending" }, status: 202))
  end

  it "sends with the token from its settings and records the message id on the mail" do
    delivery_method.deliver!(message)

    expect(message.lettermint_message_id).to eq("msg-1")
    expect(message["X-LM-Message-Id"].to_s).to eq("msg-1")
    expect(message).to be_lettermint_delivered
    expect(a_request(:post, api_url("/send")).with(headers: { "x-lettermint-token" => "lm_settings_token" }))
      .to have_been_made
  end

  it "reuses the idempotency key when the same mail is delivered again" do
    2.times { delivery_method.deliver!(message) }

    key = message.lettermint_idempotency_key
    expect(a_request(:post, api_url("/send")).with(headers: { "Idempotency-Key" => key })).to have_been_made.twice
    expect(message.header.fields.count { _1.name == "X-LM-Message-Id" }).to eq(1)
  end

  it "returns the SendResult when return_response is set" do
    result = described_class.new(return_response: true).deliver!(message)

    expect(result).to be_a(LettermintRuby::SendResult)
  end

  it "works as a Mail delivery method" do
    message.delivery_method(described_class)
    message.deliver

    expect(message.lettermint_message_id).to eq("msg-1")
  end

  it "delivers a batch and sets each message id" do
    stub_request(:post, api_url("/send/batch")).to_return(
      json_response([{ message_id: "b1", status: "pending" }, { message_id: "b2", status: "pending" }], status: 202)
    )
    other = message.dup

    delivery_method.deliver_batch!([message, other])

    expect([message, other].map(&:lettermint_message_id)).to eq(%w[b1 b2])
  end
end
