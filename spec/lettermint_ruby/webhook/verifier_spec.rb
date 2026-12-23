# frozen_string_literal: true

require "openssl"

RSpec.describe LettermintRuby::Webhook::Verifier do
  subject(:verifier) { described_class.new(clock: -> { now }) }

  let(:now) { 1_766_000_000 }
  let(:body) do
    '{"id":"evt-1","event":"message.delivered","timestamp":"2026-12-17T10:00:00Z","data":{"message_id":"m1"}}'
  end

  def sign(payload, timestamp: now, secret: "whsec_test")
    "t=#{timestamp},v1=#{OpenSSL::HMAC.hexdigest('SHA256', secret, "#{timestamp}.#{payload}")}"
  end

  def headers(signature: sign(body), delivery: now.to_s)
    { "X-Lettermint-Signature" => signature, "X-Lettermint-Delivery" => delivery }.compact
  end

  def failure_reason
    verifier.verify!(body, yield)
  rescue LettermintRuby::WebhookVerificationError => e
    e.reason
  end

  it "returns the event for a valid delivery" do
    event = verifier.verify!(body, headers)

    expect(event).to have_attributes(id: "evt-1", type: "message.delivered", message_id: "m1")
  end

  it "accepts headers in any case and Rack env keys" do
    lowercase = headers.transform_keys(&:downcase)
    rack_env = { "HTTP_X_LETTERMINT_SIGNATURE" => sign(body), "HTTP_X_LETTERMINT_DELIVERY" => now.to_s }

    expect([verifier.valid?(body, lowercase), verifier.valid?(body, rack_env)]).to eq([true, true])
  end

  it "accepts any matching v1 signature" do
    signature = "t=#{now},v1=#{'0' * 64},#{sign(body).split(',').last}"

    expect(verifier.valid?(body, headers(signature:))).to be(true)
  end

  it "reports why verification failed", :aggregate_failures do
    expect(failure_reason { headers(signature: nil) }).to eq(:signature_header_missing)
    expect(failure_reason { headers(signature: "v1=abc") }).to eq(:signature_header_malformed)
    expect(failure_reason { headers(delivery: nil) }).to eq(:delivery_header_missing)
    expect(failure_reason { headers(delivery: (now - 1).to_s) }).to eq(:delivery_timestamp_mismatch)
    expect(failure_reason { headers(signature: sign(body, secret: "whsec_other")) }).to eq(:signature_mismatch)
  end

  it "reports missing headers when no headers are given" do
    expect { verifier.verify!(body, nil) }.to raise_error(LettermintRuby::WebhookVerificationError) { |error|
      expect(error.reason).to eq(:signature_header_missing)
      expect(error.message).to include("no headers")
    }
  end

  it "does not show the secret in inspect" do
    expect(verifier.inspect).not_to include("whsec_test")
  end

  it "rejects deliveries outside the tolerance" do
    old = now - 301

    expect { verifier.verify!(body, headers(signature: sign(body, timestamp: old), delivery: old.to_s)) }
      .to raise_error(LettermintRuby::WebhookVerificationError) { expect(_1.reason).to eq(:timestamp_out_of_tolerance) }
  end

  it "rejects a body that is not a JSON event" do
    payload = "[1, 2]"

    expect { verifier.verify!(payload, headers(signature: sign(payload))) }
      .to raise_error(LettermintRuby::WebhookVerificationError) { expect(_1.reason).to eq(:payload_invalid) }
  end

  it "requires a signing secret" do
    LettermintRuby.configuration.webhook_secret = nil

    expect { described_class.new }.to raise_error(LettermintRuby::ConfigurationError)
  end
end
