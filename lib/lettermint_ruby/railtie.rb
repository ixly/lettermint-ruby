# frozen_string_literal: true

module LettermintRuby
  # Hooks the gem into a Rails app: the :lettermint delivery method and the app's name in the User-Agent.
  class Railtie < Rails::Railtie
    # Before action_mailer.set_configs, so config.action_mailer.lettermint_settings is accepted.
    initializer "lettermint_ruby.action_mailer", before: "action_mailer.set_configs" do
      ActiveSupport.on_load(:action_mailer) { LettermintRuby::ActionMailerIntegration.install(self) }
    end

    # Name the app and environment in the User-Agent of every API request.
    initializer "lettermint_ruby.user_agent" do |app|
      config = LettermintRuby.configuration
      config.app_name ||= app.class.module_parent_name || app.class.name
      config.environment ||= Rails.env.to_s
    end
  end
end
