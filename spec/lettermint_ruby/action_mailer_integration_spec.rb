# frozen_string_literal: true

RSpec.describe LettermintRuby::ActionMailerIntegration do
  # A mailer written the way apps wrote them for postmark-rails.
  let(:mailer) do
    Class.new(ActionMailer::Base) do
      def self.name = "InviteMailer"

      after_deliver :remember_message_id

      rescue_from(LettermintRuby::ValidationError) { |error| self.class.rescued << error }

      def invite(candidate_uuid)
        metadata["candidate_uuid"] = candidate_uuid
        tags["candidate_uuid"] = candidate_uuid
        mail(from: "noreply@example.com", to: "jane@example.com", subject: "Invite",
             message_stream: "broadcast", body: "Welcome")
      end

      def self.rescued = (@rescued ||= [])
      def self.message_ids = (@message_ids ||= [])

      private

      def remember_message_id
        self.class.message_ids << message["X-LM-Message-Id"].to_s
      end
    end
  end

  before { LettermintRuby.configuration.route_mapping = { "broadcast" => "broadcast" } }

  it "sends metadata, tags and the mapped route, and exposes the message id to callbacks" do
    stub_request(:post,
                 api_url("/send")).to_return(json_response({ message_id: "msg-9", status: "pending" }, status: 202))

    mailer.invite("cand-1").deliver_now

    expect(mailer.message_ids).to eq(["msg-9"])
    expect(a_request(:post, api_url("/send")).with do |request|
      json_body_of(request) in { route: "broadcast", metadata: { candidate_uuid: "cand-1" },
                                 tags: [{ name: "candidate_uuid", value: "cand-1" }] }
    end).to have_been_made
  end

  it "lets rescue_from handle Lettermint errors" do
    stub_request(:post, api_url("/send")).to_return(json_response({ message: "Invalid" }, status: 422))

    mailer.invite("cand-1").deliver_now

    expect(mailer.rescued.map(&:class)).to eq([LettermintRuby::ValidationError])
  end
end
