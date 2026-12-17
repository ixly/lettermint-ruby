# frozen_string_literal: true

require "mail"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem(warn_on_extra_files: false)
# lettermint-ruby.rb only exists so Bundler can require the gem by its name.
loader.ignore("#{__dir__}/lettermint-ruby.rb")
# errors.rb defines the whole error hierarchy, which Zeitwerk can't map to one constant.
loader.ignore("#{__dir__}/lettermint_ruby/errors.rb")
# The Railtie may only load when Rails is present.
loader.ignore("#{__dir__}/lettermint_ruby/railtie.rb")
loader.setup

require_relative "lettermint_ruby/errors"

# Send and track email with Lettermint (https://lettermint.co).
#
#   LettermintRuby.configure do |config|
#     config.project_token = ENV.fetch("LETTERMINT_PROJECT_TOKEN")
#   end
module LettermintRuby
  class << self
    def configuration
      @configuration ||= Configuration.new
    end

    def configure
      yield configuration
      configuration
    end

    def reset_configuration!
      @configuration = nil
    end

    # Client for the Sending API, authenticated with a Project API token.
    def sending_client(**overrides)
      SendingClient.new(configuration.with(**overrides))
    end

    # Client for the Team API (messages, suppressions), authenticated with a Team API token.
    def team_client(**overrides)
      TeamClient.new(configuration.with(**overrides))
    end
  end
end

Mail::Message.prepend(LettermintRuby::MessageExtension)

require_relative "lettermint_ruby/railtie" if defined?(Rails::Railtie)
