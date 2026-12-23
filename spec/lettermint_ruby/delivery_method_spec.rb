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

  it "uses the idempotency key from the X-Lettermint-Idempotency-Key header" do
    message["X-Lettermint-Idempotency-Key"] = "invite-42"

    delivery_method.deliver!(message)

    expect(message.lettermint_idempotency_key).to eq("invite-42")
    expect(a_request(:post, api_url("/send")).with do |req|
      req.headers["Idempotency-Key"] == "invite-42" && !json_body_of(req).key?(:headers)
    end).to have_been_made
  end

  it "does not show the token in inspect" do
    expect(delivery_method.inspect).to include("[REDACTED]")
    expect(delivery_method.inspect).not_to include("lm_settings_token")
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

  it "records the message ids of earlier batches when a later batch fails" do
    stub_const("LettermintRuby::SendingClient::BATCH_SIZE", 1)
    stub_request(:post, api_url("/send/batch"))
      .to_return(json_response([{ message_id: "b1", status: "pending" }], status: 202)).then
      .to_return(json_response({ message: "Invalid" }, status: 422))
    other = message.dup

    expect { delivery_method.deliver_batch!([message, other]) }
      .to raise_error(LettermintRuby::ValidationError) { expect(_1.partial_results.map(&:message_id)).to eq(["b1"]) }
    expect([message, other].map(&:lettermint_message_id)).to eq(["b1", nil])
  end
end
