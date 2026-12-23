# frozen_string_literal: true

require "excon"
require "json"
require "uri"

module LettermintRuby
  # JSON over HTTPS to the Lettermint API, with error mapping and retries.
  #
  # A request is retried on connection errors, timeouts, 429 and 5xx responses, and on a 409 for an
  # idempotent request that is still in progress. A POST is only retried when the caller marks it
  # safe (an Idempotency-Key, or a key on every batch item), so a retry can never send an email twice.
  #
  # A Retry-After header (429, 503) sets the delay. When it asks for longer than retry_max_delay,
  # the error is raised right away: retrying sooner is bound to fail again.
  class HttpClient
    JSON_TYPE = "application/json"

    def initialize(config, auth_headers:, sleeper: ->(seconds) { sleep(seconds) })
      @config = config
      @auth_headers = auth_headers
      @sleeper = sleeper
      @base_uri = URI(config.base_url)
    end

    def get(path, query: {}, accept: JSON_TYPE)
      request(:get, path, query:, accept:)
    end

    def post(path, body:, idempotency_key: nil, retry_safe: !idempotency_key.nil?)
      headers = idempotency_key ? { "Idempotency-Key" => idempotency_key } : {}
      request(:post, path, body:, headers:, retry_safe:)
    end

    def delete(path)
      request(:delete, path)
    end

    def inspect = "#<#{self.class.name} base_url=#{@config.base_url.inspect} auth_headers=[REDACTED]>"

    private

    attr_reader :config

    def request(method, path, query: {}, body: nil, headers: {}, accept: JSON_TYPE, retry_safe: true)
      with_retries(enabled: retry_safe) do
        response = perform(method, path, query:, body:, headers: headers.merge("Accept" => accept))
        parse(response, accept)
      end
    end

    def perform(method, path, query:, body:, headers:)
      connection.request(
        method:,
        path: "#{@base_uri.path.chomp('/')}#{path}",
        query: query.compact,
        body: body && JSON.generate(body),
        headers:
      )
    rescue Excon::Error::Timeout => e
      raise TimeoutError, "Lettermint #{method.upcase} #{path} timed out: #{e.message}"
    rescue Excon::Error => e # socket, certificate and any other Excon error; the original stays in #cause
      raise ConnectionError, "Lettermint #{method.upcase} #{path} failed: #{e.message}"
    end

    def connection
      @connection ||= Excon.new(
        "#{@base_uri.scheme}://#{@base_uri.host}:#{@base_uri.port}",
        headers: @auth_headers.merge("Content-Type" => JSON_TYPE, "User-Agent" => config.user_agent),
        connect_timeout: config.open_timeout,
        read_timeout: config.read_timeout,
        write_timeout: config.read_timeout,
        persistent: true
      )
    end

    def with_retries(enabled:)
      attempt = 0
      begin
        attempt += 1
        yield
      rescue Error => e
        raise unless enabled && e.retryable? && attempt <= config.max_retries

        delay = retry_delay(e, attempt)
        raise if delay.nil?

        @sleeper.call(delay)
        retry
      end
    end

    # Seconds to wait before the next attempt, or nil when Retry-After asks for longer than
    # retry_max_delay and retrying is pointless.
    def retry_delay(error, attempt)
      retry_after = error.retry_after if error.respond_to?(:retry_after)
      return (retry_after unless retry_after > config.retry_max_delay) if retry_after

      [config.retry_base_delay * (2**(attempt - 1)), config.retry_max_delay].min
    end

    def parse(response, accept)
      return decode(response, accept) if response.status.between?(200, 299)

      raise ErrorResponse.new(response).to_error
    end

    def decode(response, accept)
      body = response.body
      return text(body, response.headers["Content-Type"]) if accept.start_with?("text/")
      return body unless accept == JSON_TYPE
      return {} if body.to_s.strip.empty?

      JSON.parse(body, symbolize_names: true)
    rescue JSON::ParserError => e
      raise ResponseError.new("Lettermint returned invalid JSON: #{e.message}", status: response.status, body:)
    end

    # HTML and text bodies as UTF-8 strings, converted from the response charset when it names another one.
    def text(body, content_type)
      encoding = charset_encoding(content_type)
      string = body.to_s.dup

      if encoding && ![Encoding::UTF_8, Encoding::US_ASCII].include?(encoding)
        string.force_encoding(encoding).encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
      else
        string.force_encoding(Encoding::UTF_8).scrub
      end
    end

    def charset_encoding(content_type)
      charset = content_type.to_s[/charset="?([^";\s]+)/i, 1]
      Encoding.find(charset) if charset
    rescue ArgumentError # an unknown charset
      nil
    end
  end
end
