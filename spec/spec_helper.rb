# frozen_string_literal: true

require "action_mailer"
require "lettermint-ruby"
require "webmock/rspec"

Dir[File.join(__dir__, "support/**/*.rb")].each { |file| require file }

LettermintRuby::ActionMailerIntegration.install
ActionMailer::Base.delivery_method = :lettermint

RSpec.configure do |config|
  config.example_status_persistence_file_path = ".rspec_status"
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  config.include LettermintHelpers

  config.before do
    LettermintRuby.reset_configuration!
    LettermintRuby.configure do |lettermint|
      lettermint.project_token = "lm_project_test"
      lettermint.team_token = "lm_team_test"
      lettermint.webhook_secret = "whsec_test"
      lettermint.retry_base_delay = 0
      lettermint.retry_max_delay = 0
    end
  end
end

WebMock.disable_net_connect!
