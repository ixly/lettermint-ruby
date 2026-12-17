# frozen_string_literal: true

module LettermintRuby
  # Lets an ActionMailer set Lettermint fields on the message it builds:
  #
  #   class InviteMailer < ApplicationMailer
  #     def invite(candidate)
  #       metadata["candidate_uuid"] = candidate.uuid
  #       tags["candidate_uuid"] = candidate.uuid
  #       mail(to: candidate.email, subject: "Invite", route: "broadcast")
  #     end
  #   end
  module MailerExtension
    def metadata = message.metadata

    def metadata=(value)
      message.metadata = value
    end

    def tags = message.tags

    def tags=(value)
      message.tags = value
    end
  end
end
