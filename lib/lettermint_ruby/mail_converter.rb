# frozen_string_literal: true

require "base64"

module LettermintRuby
  # Converts a Mail::Message into a Sending API payload.
  #
  # Headers that Lettermint sets itself or that carry Lettermint options (route, message_stream,
  # tag) are not forwarded as email headers. Other custom headers are.
  class MailConverter
    MAX_EMAIL_SIZE = 50 * 1024 * 1024 # Lettermint's limit, attachments counted in base64
    CONTENT_ID_PATTERN = /\A[a-zA-Z0-9._@-]+\z/
    OPTION_HEADERS = %w[message-stream message_stream route tag x-lettermint-idempotency-key].freeze
    RESERVED_HEADERS = %w[
      bcc cc content-transfer-encoding content-type date from message-id mime-version
      received reply-to return-path sender subject to x-lm-message-id
    ].freeze

    def self.call(message, config = LettermintRuby.configuration) = new(message, config).payload

    def initialize(message, config)
      @message = message
      @config = config
    end

    def payload
      @message.ready_to_send!

      payload = {
        from: required_from,
        to: addresses(:to),
        cc: addresses(:cc),
        bcc: addresses(:bcc),
        reply_to: addresses(:reply_to),
        subject: @message.subject.to_s,
        html: html_body,
        text: text_body,
        route: route,
        tag: header_value("tag"),
        tags: tags,
        metadata: metadata,
        headers: custom_headers,
        attachments: attachments
      }.reject { |_key, value| blank?(value) }

      check_size!(payload)
      payload
    end

    private

    def required_from
      addresses(:from).first || raise(InvalidMessageError, "The email has no From address")
    end

    # Mail parses an address it can't read (e.g. "jan@@example.com") as unstructured text, without addresses.
    def addresses(field)
      header = @message[field]
      return [] if header.nil?
      return Array(header.formatted) if header.respond_to?(:formatted)

      raise InvalidMessageError.new("The email has an invalid #{field} address", field:)
    end

    def html_body
      return @message.html_part&.decoded if @message.multipart?

      @message.body.decoded if @message.mime_type == "text/html"
    end

    def text_body
      return @message.text_part&.decoded if @message.multipart?

      @message.body.decoded if @message.mime_type.nil? || @message.mime_type == "text/plain"
    end

    def route
      @config.route_for(route: header_value("route"), stream: header_value("message-stream"))
    end

    # Lettermint rejects a tag with an empty value, so those are left out.
    def tags
      @message.tags.filter_map do |name, value|
        { name: name.to_s, value: value.to_s } unless value.to_s.strip.empty?
      end
    end

    # Lettermint only accepts string values.
    def metadata
      @message.metadata.compact.to_h { |key, value| [key.to_s, value.to_s] }
    end

    def custom_headers
      @message.header.fields.each_with_object({}) do |field, headers|
        name = field.name.downcase
        next if RESERVED_HEADERS.include?(name) || OPTION_HEADERS.include?(name)

        headers[field.name] = field.value.to_s
      end
    end

    def attachments
      @message.attachments.map do |attachment|
        {
          filename: attachment.filename,
          content: Base64.strict_encode64(attachment.decoded),
          content_type: attachment.mime_type,
          content_id: (content_id(attachment) if attachment.inline?)
        }.compact
      end
    end

    # Mail wraps content ids in angle brackets, Lettermint wants the bare id.
    def content_id(attachment)
      id = attachment.content_id.to_s.delete_prefix("<").delete_suffix(">")
      return id if id.match?(CONTENT_ID_PATTERN)

      raise InvalidMessageError, "Inline attachment #{attachment.filename} has an invalid content id: #{id.inspect}"
    end

    def header_value(name)
      value = @message.header[name]&.value
      blank?(value) ? nil : value.to_s
    end

    def check_size!(payload)
      contents = payload.fetch(:attachments, []).map { |attachment| attachment[:content] }
      size = [payload[:html], payload[:text], *contents].sum { |part| part.to_s.bytesize }
      return if size <= MAX_EMAIL_SIZE

      raise InvalidMessageError, "The email is #{size / 1024 / 1024} MB, Lettermint accepts at most 50 MB"
    end

    def blank?(value) = value.nil? || (value.respond_to?(:empty?) && value.empty?)
  end
end
