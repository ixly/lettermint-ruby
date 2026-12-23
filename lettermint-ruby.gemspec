# frozen_string_literal: true

require_relative "lib/lettermint_ruby/version"

Gem::Specification.new do |spec|
  spec.name = "lettermint-ruby"
  spec.version = LettermintRuby::VERSION
  spec.authors = ["Ixly"]
  spec.email = ["sdteam@ixly.nl"]

  spec.summary = "Send and track email with Lettermint from Ruby and Rails"
  spec.description = "An ActionMailer delivery method, a Sending and Team API client and webhook " \
                     "verification for Lettermint, the European email service."
  spec.homepage = "https://github.com/ixly/lettermint-ruby"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb", "README.md", "CHANGELOG.md", "LICENSE.txt"]
  spec.require_paths = ["lib"]

  spec.add_dependency "base64"
  spec.add_dependency "excon", ">= 0.100", "< 2"
  spec.add_dependency "mail", "~> 2.8"
  spec.add_dependency "zeitwerk", "~> 2.6"
end
