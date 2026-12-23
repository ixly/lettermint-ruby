# frozen_string_literal: true

RSpec.describe LettermintRuby::MailConverter do
  subject(:payload) { described_class.call(message) }

  let(:message) do
    Mail.new do
      from "Ixly <noreply@example.com>"
      to ["Jane Doe <jane@example.com>", "john@example.com"]
      cc "copy@example.com"
      reply_to "support@example.com"
      subject "Your invitation"
    end
  end

  context "with an HTML and a text part" do
    before do
      message.html_part = Mail::Part.new do
        content_type "text/html; charset=UTF-8"
        body "<p>Welcome</p>"
      end
      message.text_part = Mail::Part.new { body "Welcome" }
    end

    it "maps addresses, subject and both bodies" do
      expect(payload).to include(
        from: "Ixly <noreply@example.com>",
        to: ["Jane Doe <jane@example.com>", "john@example.com"],
        cc: ["copy@example.com"],
        reply_to: ["support@example.com"],
        subject: "Your invitation",
        html: "<p>Welcome</p>",
        text: "Welcome"
      )
      expect(payload).not_to have_key(:bcc)
    end
  end

  it "uses a single-part HTML body as html" do
    message.content_type = "text/html; charset=UTF-8"
    message.body = "<p>Hi</p>"

    expect(payload).to include(html: "<p>Hi</p>")
    expect(payload).not_to have_key(:text)
  end

  it "uses a plain body as text" do
    message.body = "Hi"

    expect(payload).to include(text: "Hi")
  end

  it "sends metadata and tags with string values" do
    message.metadata = { candidate_uuid: "abc", attempt: 2, empty: nil }
    message.tags["candidate_uuid"] = "abc"

    expect(payload).to include(
      metadata: { "candidate_uuid" => "abc", "attempt" => "2" },
      tags: [{ name: "candidate_uuid", value: "abc" }]
    )
  end

  it "leaves out tags with a blank value, which Lettermint rejects" do
    message.tags.merge!("candidate_uuid" => "abc", "empty" => "", "missing" => nil, "spaces" => " ")

    expect(payload[:tags]).to eq([{ name: "candidate_uuid", value: "abc" }])
  end

  it "does not forward the idempotency key header as an email header" do
    message["X-Lettermint-Idempotency-Key"] = "invite-42"

    expect(payload).not_to have_key(:headers)
  end

  it "reads route and tag from headers without forwarding them as email headers" do
    message["route"] = "broadcast"
    message["tag"] = "invite"
    message["X-Correlation-Id"] = "corr-1"

    expect(payload).to include(route: "broadcast", tag: "invite", headers: { "X-Correlation-Id" => "corr-1" })
  end

  it "maps a message_stream header to a route" do
    LettermintRuby.configuration.route_mapping = { "outbound" => "outgoing" }
    message[:message_stream] = "outbound"

    expect(payload).to include(route: "outgoing")
    expect(payload).not_to have_key(:headers)
  end

  describe "attachments" do
    it "base64-encodes attachments and gives inline ones a bare content id" do
      message.html_part = Mail::Part.new do
        content_type "text/html"
        body "<img src='cid:logo'>"
      end
      message.attachments["report.pdf"] = { mime_type: "application/pdf", content: "PDF" }
      message.attachments.inline["logo.png"] = "PNG"

      report, logo = payload[:attachments]

      expect(report).to eq(filename: "report.pdf", content: "UERG", content_type: "application/pdf")
      expect(logo).to include(filename: "logo.png", content: "UE5H", content_type: "image/png")
      expect(logo[:content_id]).to match(/\A[^<>]+@[^<>]+\z/)
    end

    it "rejects an email over Lettermint's 50 MB limit" do
      message.body = "Big"
      message.attachments["big.bin"] = "x" * 38 * 1024 * 1024

      expect { payload }.to raise_error(LettermintRuby::InvalidMessageError, /50 MB/)
    end
  end

  it "requires a From address" do
    message.from = nil

    expect { payload }.to raise_error(LettermintRuby::InvalidMessageError, /From/)
  end

  it "rejects an address Mail can't parse and names the field", :aggregate_failures do
    %i[to cc bcc from reply_to].each do |field|
      fields = { from: "noreply@example.com", to: "jane@example.com", subject: "Hi", body: "Hello" }
      message = Mail.new(fields.merge(field => "jan@@example.com"))

      expect { described_class.call(message) }.to raise_error(LettermintRuby::InvalidMessageError) { |error|
        expect(error.field).to eq(field)
        expect(error.message).to eq("The email has an invalid #{field} address")
      }
    end
  end
end
