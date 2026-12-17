# frozen_string_literal: true

require "excon"
require "json"
require "uri"

module LettermintRuby
  # JSON over HTTPS to the Lettermint API, with error mapping and retries.
  #
  # A request is retried on connection errors, timeouts, 429 and 5xx responses. A POST is only
  # retried when the caller marks it safe (an Idempotency-Key, or a key on every batch item),
  # so a retry can never send an email twice.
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
    rescue Excon::Error::Socket, Excon::Error::Certificate => e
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

        @sleeper.call(retry_delay(e, attempt))
        retry
      end
    end

    def retry_delay(error, attempt)
      return [error.retry_after, config.retry_max_delay].min if error.is_a?(RateLimitError) && error.retry_after

      [config.retry_base_delay * (2**(attempt - 1)), config.retry_max_delay].min
    end

    def parse(response, accept)
      return decode(response.body, accept) if response.status.between?(200, 299)

      raise ErrorResponse.new(response).to_error
    end

    def decode(body, accept)
      return body unless accept == JSON_TYPE
      return {} if body.to_s.strip.empty?

      JSON.parse(body, symbolize_names: true)
    end
  end
end
