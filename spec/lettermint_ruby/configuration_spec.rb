# frozen_string_literal: true

RSpec.describe LettermintRuby::Configuration do
  subject(:config) { described_class.new }

  describe "#with" do
    it "returns a copy with the overrides and leaves the original alone" do
      copy = config.with(project_token: "lm_other", max_retries: 5)

      expect([copy.project_token, copy.max_retries]).to eq(["lm_other", 5])
      expect([config.project_token, config.max_retries]).to eq([nil, 2])
    end

    it "rejects unknown settings" do
      expect { config.with(api_key: "x") }.to raise_error(ArgumentError, /api_key/)
    end
  end

  describe "#route_for" do
    before do
      config.route_mapping = { "outbound" => "outgoing", "broadcast" => "broadcast" }
      config.default_route = "outgoing"
    end

    it "prefers an explicit route" do
      expect(config.route_for(route: "transactional", stream: "broadcast")).to eq("transactional")
    end

    it "maps a stream name to its route" do
      expect(config.route_for(stream: "outbound")).to eq("outgoing")
    end

    it "uses an unmapped stream name as the route" do
      expect(config.route_for(stream: "newsletters")).to eq("newsletters")
    end

    it "falls back to the default route" do
      expect(config.route_for).to eq("outgoing")
    end
  end

  describe "#inspect" do
    it "redacts tokens and the webhook secret" do
      config.project_token = "lm_project_secret"
      config.team_token = "lm_team_secret"
      config.webhook_secret = "whsec_secret"

      expect(config.inspect).to include("project_token=[REDACTED]", "webhook_secret=[REDACTED]", "max_retries=2")
      expect(config.inspect).not_to match(/lm_project_secret|lm_team_secret|whsec_secret/)
    end
  end

  describe "#user_agent" do
    it "names the gem and Ruby, plus the app and environment when known" do
      config.app_name = "AssessmentPlatform"
      config.environment = "production"

      expect(config.user_agent)
        .to eq("lettermint-ruby/#{LettermintRuby::VERSION} (Ruby #{RUBY_VERSION}; AssessmentPlatform production)")
    end
  end
end
