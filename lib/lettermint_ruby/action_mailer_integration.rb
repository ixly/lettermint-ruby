# frozen_string_literal: true

module LettermintRuby
  # Registers the :lettermint delivery method and the mailer helpers with ActionMailer.
  # The Railtie calls this; call it yourself when you use ActionMailer without Rails.
  module ActionMailerIntegration
    def self.install(base = ActionMailer::Base)
      base.add_delivery_method(:lettermint, DeliveryMethod)
      base.include(MailerExtension)
    end
  end
end
