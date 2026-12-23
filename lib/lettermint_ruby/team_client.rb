# frozen_string_literal: true

module LettermintRuby
  # Team API client for messages and suppressions, authenticated with a Team API token.
  #
  #   client = LettermintRuby.team_client
  #   client.messages(tags: { candidate_uuid: uuid }).first(20)
  #   client.message_html(message_id)
  #
  # List methods return a lazy enumerator that follows Lettermint's cursor pagination,
  # so pages are only fetched when they are read.
  class TeamClient
    SUPPRESSION_BATCH_SIZE = 1000

    def initialize(config = LettermintRuby.configuration, http: nil)
      token = config.team_token
      raise ConfigurationError, "A Lettermint team token is required for the Team API" if blank?(token)

      @http = http || HttpClient.new(config, auth_headers: { "Authorization" => "Bearer #{token}" })
    end

    # Filters: search (matches sender and recipients), tags (Hash of name => value),
    # tag, route_id, domain_id, project, type, status, from_email, subject,
    # from_date, to_date (Date or "YYYY-MM-DD"). Also sort and page_size.
    def messages(sort: nil, page_size: nil, tags: {}, **filters)
      query = filter_params(filters).merge(tag_params(tags))
      paginate("/messages", query.merge("sort" => sort, "page[size]" => page_size))
    end

    def message(id) = @http.get("/messages/#{escape(id)}")

    def message_html(id) = @http.get("/messages/#{escape(id)}/html", accept: "text/html")

    def message_text(id) = @http.get("/messages/#{escape(id)}/text", accept: "text/plain")

    # The raw RFC 822 source. Raises GoneError when the message is past its retention period.
    def message_source(id) = @http.get("/messages/#{escape(id)}/source", accept: "message/rfc822")

    def message_events(id, sort: nil, include_machine_events: nil, page_size: nil)
      query = { "sort" => sort, "include_machine_events" => include_machine_events, "page[size]" => page_size }
      paginate("/messages/#{escape(id)}/events", query)
    end

    # Filters: scope, route_id, project_id, value, reason, start_date, end_date.
    def suppressions(sort: nil, page_size: nil, start_date: nil, end_date: nil, **filters)
      query = filter_params(filters).merge(
        "filter[startDate]" => format_date(start_date),
        "filter[endDate]" => format_date(end_date)
      )
      paginate("/suppressions", query.merge("sort" => sort, "page[size]" => page_size))
    end

    # Suppresses email addresses in requests of 1000. Returns the combined
    # { created: [...], skipped: [...] } of all requests.
    def add_suppressions(emails, reason: "manual", scope: "team", project_id: nil, route_id: nil, applies_to: nil)
      base = { reason:, scope:, project_id:, route_id:, applies_to: }.compact

      Array(emails).each_slice(SUPPRESSION_BATCH_SIZE).with_object({ created: [], skipped: [] }) do |batch, result|
        data = data_of(@http.post("/suppressions", body: base.merge(emails: batch)))
        result[:created].concat(Array(data[:created]))
        result[:skipped].concat(Array(data[:skipped]))
      end
    end

    # Removes a suppression by id. Returns status "removed", or "review_ticket_created" when
    # Lettermint support has to review the removal first (e.g. after a spam complaint).
    def remove_suppression(id) = @http.delete("/suppressions/#{escape(id)}")

    private

    def paginate(path, query)
      Enumerator.new do |yielder|
        cursor = nil
        loop do
          page = @http.get(path, query: query.merge("page[cursor]" => cursor))
          data_of(page).each { |item| yielder << item }
          cursor = page[:next_cursor]
          break if cursor.nil?
        end
      end.lazy
    end

    def data_of(response)
      return response[:data] if response.is_a?(Hash) && response.key?(:data)

      raise ResponseError, "Lettermint's answer has no data"
    end

    def filter_params(filters)
      filters.to_h { |name, value| ["filter[#{name}]", format_date(value)] }
    end

    # { candidate_uuid: "abc" } => { "filter[tags][0][name]" => "candidate_uuid", "filter[tags][0][value]" => "abc" }
    def tag_params(tags)
      tags.each_with_index.with_object({}) do |((name, value), index), params|
        params["filter[tags][#{index}][name]"] = name.to_s
        params["filter[tags][#{index}][value]"] = value.to_s
      end
    end

    def format_date(value) = value.respond_to?(:strftime) ? value.strftime("%Y-%m-%d") : value

    def escape(id) = URI.encode_www_form_component(id.to_s)

    def blank?(value) = value.nil? || value.to_s.strip.empty?
  end
end
