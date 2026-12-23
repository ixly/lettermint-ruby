# frozen_string_literal: true

module LettermintRuby
  # Settings shared by the clients, the delivery method and the webhook verifier.
  # Every client works on its own copy (see #with), so per-call overrides never leak.
  class Configuration
    DEFAULT_BASE_URL = "https://api.lettermint.co/v1"

    ATTRIBUTES = %i[
      app_name
      base_url
      default_route
      environment
      max_retries
      open_timeout
      project_token
      read_timeout
      retry_base_delay
      retry_max_delay
      route_mapping
      team_token
      webhook_secret
      webhook_tolerance
    ].freeze

    SECRET_ATTRIBUTES = %i[project_token team_token webhook_secret].freeze

    attr_accessor(*ATTRIBUTES)

    def initialize
      @base_url = DEFAULT_BASE_URL
      @max_retries = 2
      @open_timeout = 10
      @read_timeout = 30
      @retry_base_delay = 0.5
      @retry_max_delay = 10
      @route_mapping = {}
      @webhook_tolerance = 300
    end

    def with(**overrides)
      unknown = overrides.keys - ATTRIBUTES
      raise ArgumentError, "Unknown setting(s): #{unknown.join(', ')}" if unknown.any?

      dup.tap do |copy|
        overrides.each { |name, value| copy.public_send(:"#{name}=", value) }
      end
    end

    # Lettermint route for a message: an explicit route wins, then the mapped stream
    # (e.g. a Postmark message stream name), then the default route.
    def route_for(route: nil, stream: nil)
      return route if present?(route)
      return route_mapping.fetch(stream.to_s) { route_mapping.fetch(stream.to_sym, stream.to_s) } if present?(stream)

      default_route
    end

    # Tokens and the webhook secret are shown as [REDACTED], so they don't end up in logs or consoles.
    def inspect
      values = ATTRIBUTES.map do |name|
        value = public_send(name)
        "#{name}=#{SECRET_ATTRIBUTES.include?(name) && !value.nil? ? '[REDACTED]' : value.inspect}"
      end
      "#<#{self.class.name} #{values.join(', ')}>"
    end

    def user_agent
      app = [app_name, environment].compact.join(" ")
      details = ["Ruby #{RUBY_VERSION}", (app unless app.empty?)].compact.join("; ")

      "lettermint-ruby/#{VERSION} (#{details})"
    end

    private

    def present?(value)
      !value.nil? && !value.to_s.strip.empty?
    end
  end
end
