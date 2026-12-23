# frozen_string_literal: true

RSpec.describe LettermintRuby::SendingClient do
  subject(:client) { LettermintRuby.sending_client }

  let(:payload) { { from: "App <app@example.com>", to: ["jane@example.com"], subject: "Hi", text: "Hello" } }

  it "requires a project token" do
    expect { LettermintRuby.sending_client(project_token: nil) }
      .to raise_error(LettermintRuby::ConfigurationError, /project token/)
  end

  describe "#send_email" do
    it "posts the payload with the project token and a random idempotency key" do
      stub_request(:post, api_url("/send"))
        .to_return(json_response({ message_id: "msg-1", status: "pending" }, status: 202))

      result = client.send_email(payload)

      expect(result).to have_attributes(message_id: "msg-1", status: "pending", scheduled?: false)
      expect(a_request(:post, api_url("/send")).with(
               body: payload.to_json,
               headers: { "x-lettermint-token" => "lm_project_test", "Idempotency-Key" => /\A\h{8}-/ }
             )).to have_been_made
    end

    it "uses a given idempotency key" do
      stub_request(:post,
                   api_url("/send")).to_return(json_response({ message_id: "m", status: "pending" }, status: 202))

      client.send_email(payload, idempotency_key: "invite-42")

      expect(a_request(:post, api_url("/send")).with(headers: { "Idempotency-Key" => "invite-42" })).to have_been_made
    end
  end

  describe "#send_batch" do
    it "sends 500 emails per request, each with its own idempotency key" do
      stub_request(:post, api_url("/send/batch")).to_return do |request|
        items = JSON.parse(request.body)
        json_response(items.map.with_index { |_, i| { message_id: "m#{i}", status: "pending" } }, status: 202)
      end

      results = client.send_batch(Array.new(501) { payload })

      expect(results.size).to eq(501)
      expect(a_request(:post, api_url("/send/batch"))).to have_been_made.twice
      expect(a_request(:post, api_url("/send/batch")).with { |req| json_body_of(req).all? { _1[:idempotency_key] } })
        .to have_been_made.twice
    end

    it "keeps an idempotency key that is already set" do
      stub_request(:post, api_url("/send/batch"))
        .to_return(json_response([{ message_id: "m", status: "pending" }], status: 202))

      client.send_batch([payload.merge(idempotency_key: "own-key")])

      expect(a_request(:post, api_url("/send/batch")).with do |req|
        json_body_of(req).first[:idempotency_key] == "own-key"
      end)
        .to have_been_made
    end

    it "puts the results of earlier requests on the error when a later request fails" do
      stub_request(:post, api_url("/send/batch"))
        .to_return(json_response(Array.new(500) { { message_id: "m#{_1}", status: "pending" } }, status: 202)).then
        .to_return(json_response({}, status: 500))

      expect { client.send_batch(Array.new(501) { payload }) }.to raise_error(LettermintRuby::ServerError) { |error|
        expect(error.partial_results.size).to eq(500)
        expect(error.partial_results.first.message_id).to eq("m0")
      }
    end

    it "has no partial results when the first request fails" do
      stub_request(:post, api_url("/send/batch")).to_return(json_response({ message: "Invalid" }, status: 422))

      expect { client.send_batch([payload]) }
        .to raise_error(LettermintRuby::ValidationError) { expect(_1.partial_results).to eq([]) }
    end
  end

  it "raises a ResponseError when Lettermint's answer has no message id" do
    stub_request(:post, api_url("/send")).to_return(json_response({ status: "pending" }, status: 202))

    expect { client.send_email(payload) }.to raise_error(LettermintRuby::ResponseError, /message_id/)
  end
end
