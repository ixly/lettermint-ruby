# frozen_string_literal: true

RSpec.describe LettermintRuby::ValidationError do
  describe "#recipient_error?" do
    def error(field_errors) = described_class.new(status: 422, field_errors:)

    it "is a recipient error when a field error is about to, cc or bcc", :aggregate_failures do
      expect(error("to" => ["The to field is required."])).to be_recipient_error
      expect(error("cc.0" => ["Invalid address."])).to be_recipient_error
      expect(error(bcc: ["Invalid address."])).to be_recipient_error
    end

    it "is no recipient error for other fields", :aggregate_failures do
      expect(error("subject" => ["Required."])).not_to be_recipient_error
      expect(error("tokens" => ["Invalid."])).not_to be_recipient_error
      expect(error({})).not_to be_recipient_error
    end
  end
end
