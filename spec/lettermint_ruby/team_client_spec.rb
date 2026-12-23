# frozen_string_literal: true

require "date"

RSpec.describe LettermintRuby::TeamClient do
  subject(:client) { LettermintRuby.team_client }

  def page(data, next_cursor: nil)
    json_response({ data:, path: "", per_page: 30, next_cursor:, next_page_url: nil, prev_cursor: nil,
                    prev_page_url: nil })
  end

  it "requires a team token" do
    expect { LettermintRuby.team_client(team_token: nil) }.to raise_error(LettermintRuby::ConfigurationError)
  end

  describe "#messages" do
    it "follows the cursor across pages, lazily" do
      stub_request(:get, %r{/v1/messages(\?|\z)}).to_return do |request|
        if query_of(request)["page[cursor]"] == "c2"
          page([{ id: "m3" }])
        else
          page([{ id: "m1" }, { id: "m2" }],
               next_cursor: "c2")
        end
      end

      messages = client.messages

      expect(a_request(:get, %r{/v1/messages})).not_to have_been_made
      expect(messages.map { _1[:id] }.to_a).to eq(%w[m1 m2 m3])
      expect(a_request(:get, %r{/v1/messages})).to have_been_made.twice
    end

    it "sends filters, tag pairs and dates as Lettermint query parameters" do
      stub_request(:get, %r{/v1/messages\?}).to_return(page([]))

      client.messages(tags: { candidate_uuid: "abc-123" }, search: "jane@example.com",
                      from_date: Date.new(2026, 12, 1), page_size: 100).to_a

      expect(a_request(:get, %r{/v1/messages\?}).with do |request|
        query_of(request) == {
          "filter[tags][0][name]" => "candidate_uuid", "filter[tags][0][value]" => "abc-123",
          "filter[search]" => "jane@example.com", "filter[from_date]" => "2026-12-01", "page[size]" => "100"
        }
      end).to have_been_made
    end
  end

  describe "message details" do
    it "fetches a message, its HTML body and its events" do
      stub_request(:get, api_url("/messages/m1")).to_return(json_response({ id: "m1", subject: "Hi" }))
      stub_request(:get, api_url("/messages/m1/html")).to_return(body: "<p>Hi</p>")
      stub_request(:get, %r{/v1/messages/m1/events}).to_return(page([{ event: "delivered" }]))

      expect(client.message("m1")).to include(subject: "Hi")
      expect(client.message_html("m1")).to eq("<p>Hi</p>")
      expect(client.message_events("m1").to_a).to eq([{ event: "delivered" }])
    end

    it "raises GoneError when the source is past retention" do
      stub_request(:get, api_url("/messages/old/source")).to_return(json_response({ message: "Gone" }, status: 410))

      expect { client.message_source("old") }.to raise_error(LettermintRuby::GoneError)
    end
  end

  describe "#add_suppressions" do
    it "adds addresses in batches of 1000 and combines the results" do
      stub_request(:post, api_url("/suppressions")).to_return do |request|
        emails = json_body_of(request)[:emails]
        json_response({ message: "ok", data: { created: emails.first(1), skipped: emails.drop(1) } }, status: 201)
      end

      result = client.add_suppressions(Array.new(1001) { "user#{_1}@example.com" }, reason: "hard_bounce")

      expect(result[:created]).to eq(%w[user0@example.com user1000@example.com])
      expect(result[:skipped].size).to eq(999)
      expect(a_request(:post, api_url("/suppressions"))
        .with { |req| json_body_of(req) in { reason: "hard_bounce", scope: "team" } }).to have_been_made.twice
    end
  end

  it "raises a ResponseError when a page has no data" do
    stub_request(:get, %r{/v1/messages(\?|\z)}).to_return(json_response({ message: "ok" }))

    expect { client.messages.first }.to raise_error(LettermintRuby::ResponseError)
  end

  describe "#remove_suppression" do
    it "deletes the suppression by id" do
      stub_request(:delete, api_url("/suppressions/s1"))
        .to_return(json_response({ success: true, status: "removed", message: "Removed" }))

      expect(client.remove_suppression("s1")).to include(status: "removed")
    end
  end
end
