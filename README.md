# lettermint-ruby

Send and track email with [Lettermint](https://lettermint.co), the European email service, from Ruby and Rails.

- An ActionMailer and Mail delivery method that sends through the Lettermint Sending API
- Metadata, tags and routes on your mailers, and Lettermint's message id on every delivered mail
- A Team API client for messages (list, details, HTML and text body, events) and suppressions
- Webhook signature verification that returns typed events with a normalised delivery status
- Safe retries: every send carries an idempotency key, so a retry never sends an email twice

> This is not the [`lettermint`](https://rubygems.org/gems/lettermint) gem. This gem uses its own
> `LettermintRuby` namespace, so the two never clash.

## Installation

```ruby
# Gemfile
gem "lettermint-ruby"
```

Requires Ruby 3.3 or newer. Rails is optional.

## Configuration

```ruby
# config/initializers/lettermint.rb
LettermintRuby.configure do |config|
  config.project_token = ENV.fetch("LETTERMINT_PROJECT_TOKEN")  # Sending API (lm_...)
  config.team_token = ENV["LETTERMINT_TEAM_TOKEN"]             # Team API (lm_team_...), optional
  config.webhook_secret = ENV["LETTERMINT_WEBHOOK_SECRET"]     # whsec_..., optional

  # Optional
  config.default_route = "outgoing"                            # Lettermint's route when none is given
  config.route_mapping = { "outbound" => "outgoing" }          # message_stream name => route
  config.max_retries = 2                                       # on timeouts, 429 and 5xx
end
```

| Setting | Default | |
| --- | --- | --- |
| `base_url` | `https://api.lettermint.co/v1` | |
| `open_timeout`, `read_timeout` | 10, 30 seconds | |
| `max_retries` | 2 | Retries after the first attempt |
| `retry_base_delay`, `retry_max_delay` | 0.5, 10 seconds | Exponential backoff; `Retry-After` wins on a 429 or 503, and when it is longer than `retry_max_delay` the error is raised right away |
| `webhook_tolerance` | 300 seconds | Accepted age of a webhook delivery |
| `app_name`, `environment` | Rails app name and `Rails.env` | Added to the `User-Agent` |

## Sending with Rails

```ruby
# config/environments/production.rb
config.action_mailer.delivery_method = :lettermint
# Optional: settings for this delivery method only
config.action_mailer.lettermint_settings = { project_token: ENV.fetch("LETTERMINT_PROJECT_TOKEN") }
```

```ruby
class InviteMailer < ApplicationMailer
  after_deliver :store_message_id

  def invite(candidate)
    metadata["candidate_uuid"] = candidate.uuid  # stored with the email, returned in webhooks
    tags["candidate_uuid"] = candidate.uuid      # exact-match filter in the Team API

    mail(to: candidate.email, subject: "Your invitation", route: "broadcast", tag: "invite")
  end

  private

  def store_message_id
    message.lettermint_message_id                # also in message["X-LM-Message-Id"]
  end
end
```

- `route:` picks the Lettermint route. `message_stream:` also works and is translated with `route_mapping`, so
  mailers written for Postmark keep working.
- Metadata values and tags are sent as strings. Tag names allow `A-Z a-z 0-9 _ -` (max 32 characters), values the
  same (max 64), at most 20 tags per email. Metadata can't be used to filter messages; tags can.
- Attachments and inline images (`attachments.inline[...]`, referenced with `cid:`) are supported. Lettermint
  accepts emails up to 50 MB, attachments counted in base64.
- Tags with a blank value are left out: Lettermint rejects them.
- Other custom headers are sent as email headers.
- Every send carries an idempotency key, a random one unless you choose it. Choose it when the same mail may be
  delivered twice, e.g. by a job that is retried: `mail(..., "X-Lettermint-Idempotency-Key" => "invite-#{invite.id}")`
  or `message.lettermint_idempotency_key = "..."`. Lettermint then sends it once. The header is not sent with the
  email.

Without Rails, call `LettermintRuby::ActionMailerIntegration.install` after loading ActionMailer, or use the
delivery method with the Mail gem:

```ruby
Mail.defaults { delivery_method LettermintRuby::DeliveryMethod, project_token: "lm_..." }
```

To send many emails at once (500 per request):

```ruby
LettermintRuby::DeliveryMethod.new.deliver_batch!(messages)  # sets the message id on each
```

When a request after the first fails, the messages of the earlier requests keep their message id and the error's
`partial_results` holds their `SendResult`s (`SendingClient#send_batch` does the same).

### Sending without Mail

```ruby
result = LettermintRuby.sending_client.send_email(
  from: "Acme <noreply@acme.example>",
  to: ["jane@example.com"],
  subject: "Hello",
  html: "<p>Hi Jane</p>",
  metadata: { "order_id" => "123" },
  tags: [{ name: "campaign", value: "welcome" }]
)
result.message_id   # => "f47ac10b-..."
result.status       # => "pending"
```

## Team API: messages and suppressions

List methods return a lazy enumerator that follows Lettermint's cursor pagination.

```ruby
client = LettermintRuby.team_client

client.messages(tags: { candidate_uuid: uuid }, from_date: 30.days.ago.to_date).first(50)
client.messages(search: "jane@example.com", status: "hard_bounced").to_a

client.message(id)            # details, metadata, recipients
client.message_html(id)       # HTML body
client.message_text(id)       # text body
client.message_events(id).to_a

client.suppressions(value: "jane@example.com").to_a
client.add_suppressions(emails, reason: "hard_bounce", scope: "team")   # 1000 per request
client.remove_suppression(suppression_id)   # "removed", or "review_ticket_created" for spam complaints
```

Message content is kept for the project's retention period (28 days by default). Past it, `message_source`
raises `LettermintRuby::GoneError`.

## Webhooks

```ruby
class LettermintWebhooksController < ActionController::API
  def create
    event = LettermintRuby::Webhook::Verifier.new.verify!(request.raw_post, request.headers)
    ProcessLettermintEventJob.perform_later(event.id, event.type, event.data)
    head :ok
  rescue LettermintRuby::WebhookVerificationError => e
    Rails.logger.warn("Rejected Lettermint webhook: #{e.reason}")
    head :unauthorized
  end
end
```

Always pass the raw body. The verifier checks the HMAC-SHA256 signature, the `X-Lettermint-Delivery` timestamp
and the tolerance, like the official Lettermint SDKs, and raises `WebhookVerificationError` with a `reason`.
Lettermint retries deliveries, so store `event.id` and skip events you already processed.

```ruby
event.type              # "message.hard_bounced"
event.status            # :hard_bounce
event.message_id
event.recipient
event.metadata          # { "candidate_uuid" => "..." }
event.tags              # { "candidate_uuid" => "..." }

event.suppression_event?
event.suppression_id    # for suppression.added / suppression.removed and message.suppressed
event.suppressed_value  # the address
event.reason            # :hard_bounce, :spam_complaint, :unsubscribe, :manual
```

| Event | `status` |
| --- | --- |
| `message.sent` | `:sent` |
| `message.delivered` | `:delivered` |
| `message.soft_bounced` | `:transient` |
| `message.hard_bounced` | `:hard_bounce` |
| `message.spam_complaint` | `:spam_complaint` |
| `message.unsubscribed` | `:unsubscribed` |
| `message.suppressed` | `:suppressed` |
| `message.failed` | `:failed` |
| `message.policy_rejected` | `:policy_rejected` |
| `message.opened`, `message.clicked` | `:opened`, `:clicked` |

## Errors

All errors inherit from `LettermintRuby::Error`. API errors (`ApiError`) carry `status`, Lettermint's `code`,
`details`, `field_errors`, `retry_after` and the raw `body`. `ValidationError#recipient_error?` tells whether a
field error is about `to`, `cc` or `bcc`.

| Error | When | Retried |
| --- | --- | --- |
| `AuthenticationError` | 401, 403 | no |
| `NotFoundError` | 404 | no |
| `ConflictError` | 409, e.g. `IDEMPOTENCY_CONFLICT` | only while a request with the same key is in progress |
| `GoneError` | 410, content past retention | no |
| `PayloadTooLargeError` | 413 | no |
| `ValidationError` | 422 | no |
| `RateLimitError` | 429 (`retry_after`) | yes, unless `retry_after` is over `retry_max_delay` |
| `ServerError` | 5xx (`retry_after` on a 503) | yes, unless `retry_after` is over `retry_max_delay` |
| `TimeoutError`, `ConnectionError` | no answer (the Excon error is the `cause`) | yes |
| `ResponseError` | a success response the gem can't read | no |
| `InvalidMessageError` | caught before sending (no From, an unreadable address with its `field`, over 50 MB, bad content id) | no |
| `ConfigurationError` | a token or secret is missing | no |
| `WebhookVerificationError` | a webhook failed verification (`reason`) | |

## Moving from Postmark

| postmark / postmark-rails | lettermint-ruby |
| --- | --- |
| `delivery_method :postmark`, `postmark_settings` | `delivery_method :lettermint`, `lettermint_settings` |
| `metadata[...]` in a mailer | the same |
| `mail(message_stream: "broadcast")` | the same, with `route_mapping`, or `mail(route: "broadcast")` |
| `mail(tag: "invite")` | the same |
| `message["X-PM-Message-Id"]` | `message.lettermint_message_id` or `message["X-LM-Message-Id"]` |
| `Postmark::InvalidEmailRequestError` | `LettermintRuby::ValidationError` |
| `Postmark::InactiveRecipientError` | none: Lettermint accepts the email and sends a `message.suppressed` webhook |
| Messages API filtered on metadata | `messages(tags: {...})`: Lettermint filters on tags, not metadata |
| Bounces API `activate_bounce` | `remove_suppression(suppression_id)` |

Not covered: templates, open and click statistics, and managing domains, projects, routes or webhooks.

## Development

```sh
bundle install
bundle exec rspec
bundle exec rubocop
```

### Releasing

1. Set the new version in `lib/lettermint_ruby/version.rb` and move the changes in `CHANGELOG.md` from
   Unreleased to that version, with the date.
2. Merge that to `main`, then tag and push: `git tag v0.1.1 && git push origin v0.1.1`.
3. The Release workflow runs the specs and RuboCop and publishes the gem to rubygems.org with trusted publishing.

## License

MIT, see [LICENSE.txt](LICENSE.txt).
