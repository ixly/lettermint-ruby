# frozen_string_literal: true

require "json"
require "uri"

module LettermintHelpers
  API = "https://api.lettermint.co/v1"

  def api_url(path) = "#{API}#{path}"

  def json_response(body, status: 200, headers: {})
    { status:, body: JSON.generate(body), headers: { "Content-Type" => "application/json" }.merge(headers) }
  end

  # Query parameters of a request as a flat Hash, so bracketed keys such as
  # "filter[tags][0][name]" can be checked as they are sent.
  def query_of(request)
    URI.decode_www_form(request.uri.query.to_s).to_h
  end

  def json_body_of(request)
    JSON.parse(request.body, symbolize_names: true)
  end
end
