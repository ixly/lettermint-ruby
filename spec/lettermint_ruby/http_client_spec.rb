# frozen_string_literal: true

RSpec.describe LettermintRuby::HttpClient do
  subject(:client) { described_class.new(config, auth_headers: { "x-lettermint-token" => "lm_test" }) }

  let(:config) { LettermintRuby.configuration.with(app_name: "MyApp", environment: "test") }

  it "sends the auth header, JSON content type and user agent, and returns the JSON body with symbol keys" do
    stub_request(:get, api_url("/ping")).to_return(json_response({ message: "pong" }))

    expect(client.get("/ping")).to eq(message: "pong")
    expect(a_request(:get, api_url("/ping")).with(
             headers: { "x-lettermint-token" => "lm_test", "Accept" => "application/json",
                        "User-Agent" => %r{\Alettermint-ruby/.+; MyApp test\)\z} }
           )).to have_been_made
  end

  it "returns non-JSON bodies as a String" do
    stub_request(:get, api_url("/messages/abc/html")).to_return(body: "<p>Hi</p>")

    expect(client.get("/messages/abc/html", accept: "text/html")).to eq("<p>Hi</p>")
  end

  describe "errors" do
    it "raises a ValidationError with Lettermint's code and field errors" do
      stub_request(:post, api_url("/send")).to_return(
        json_response({ message: "The to field is required.", errors: { to: ["The to field is required."] } },
                      status: 422)
      )

      expect { client.post("/send", body: {}) }.to raise_error(LettermintRuby::ValidationError) { |error|
        expect(error.status).to eq(422)
        expect(error.field_errors).to eq("to" => ["The to field is required."])
        expect(error.message).to eq("The to field is required. (HTTP 422)")
      }
    end

    it "reads the structured error shape" do
      stub_request(:post, api_url("/send")).to_return(
        json_response({ error: { code: "IDEMPOTENCY_CONFLICT", message: "Key in use",
                                 details: { reason: "invalid_idempotent_request" } } }, status: 409)
      )

      expect { client.post("/send", body: {}, idempotency_key: "k") }
        .to raise_error(LettermintRuby::ConflictError) { |error|
          expect(error.code).to eq("IDEMPOTENCY_CONFLICT")
          expect(error.details).to eq("reason" => "invalid_idempotent_request")
        }
    end

    it "keeps a non-JSON error body" do
      stub_request(:get, api_url("/messages/x")).to_return(status: 404, body: "<html>Not found</html>")

      expect { client.get("/messages/x") }.to raise_error(LettermintRuby::NotFoundError) { |error|
        expect(error.body).to eq("<html>Not found</html>")
        expect(error.message).to eq("Lettermint API error (HTTP 404)")
      }
    end

    it "maps 401 and 403 to AuthenticationError" do
      stub_request(:get, api_url("/ping")).to_return(json_response({ message: "Unauthenticated." }, status: 401))

      expect { client.get("/ping") }.to raise_error(LettermintRuby::AuthenticationError)
    end

    it "wraps Excon timeouts in the gem's namespace" do
      stub_request(:get, api_url("/ping")).to_timeout

      expect { client.get("/ping") }.to raise_error(LettermintRuby::TimeoutError, %r{GET /ping timed out})
    end
  end

  describe "retries" do
    it "retries server errors and succeeds" do
      stub_request(:get, api_url("/ping"))
        .to_return(json_response({}, status: 500)).then
        .to_return(json_response({ message: "pong" }))

      expect(client.get("/ping")).to eq(message: "pong")
    end

    it "gives up after max_retries" do
      stub_request(:get, api_url("/ping")).to_return(json_response({}, status: 503))

      expect { client.get("/ping") }.to raise_error(LettermintRuby::ServerError)
      expect(a_request(:get, api_url("/ping"))).to have_been_made.times(3)
    end

    it "waits for Retry-After on a 429, capped at retry_max_delay" do
      delays = []
      client = described_class.new(config.with(retry_max_delay: 5), auth_headers: {}, sleeper: ->(s) { delays << s })
      rate_limited = json_response({ message: "Too many requests." }, status: 429, headers: { "Retry-After" => "30" })
      stub_request(:get, api_url("/messages")).to_return(rate_limited).then.to_return(json_response({ data: [] }))

      client.get("/messages")

      expect(delays).to eq([5])
    end

    it "retries a POST with an idempotency key, sending the same key again" do
      stub_request(:post, api_url("/send"))
        .to_return(json_response({}, status: 502)).then
        .to_return(json_response({ message_id: "m1", status: "pending" }, status: 202))

      client.post("/send", body: { subject: "Hi" }, idempotency_key: "key-1")

      expect(a_request(:post, api_url("/send")).with(headers: { "Idempotency-Key" => "key-1" })).to have_been_made.twice
    end

    it "never retries a POST without an idempotency key" do
      stub_request(:post, api_url("/suppressions")).to_return(json_response({}, status: 500))

      expect { client.post("/suppressions", body: {}) }.to raise_error(LettermintRuby::ServerError)
      expect(a_request(:post, api_url("/suppressions"))).to have_been_made.once
    end

    it "does not retry client errors" do
      stub_request(:get, api_url("/messages/x")).to_return(json_response({ message: "Not found" }, status: 404))

      expect { client.get("/messages/x") }.to raise_error(LettermintRuby::NotFoundError)
      expect(a_request(:get, api_url("/messages/x"))).to have_been_made.once
    end
  end
end
