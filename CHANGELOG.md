# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

Planned as 0.1.1.

### Added

- `ValidationError#recipient_error?`: true when a field error is about `to`, `cc` or `bcc`
- `InvalidMessageError#field` names the field of an address Mail can't parse (`:to`, `:cc`, `:bcc`, `:from`,
  `:reply_to`)
- Choose the idempotency key of a mail with the `X-Lettermint-Idempotency-Key` header; the header isn't sent
- `Error#partial_results`: when a later request of `send_batch` or `deliver_batch!` fails, the SendResults of the
  requests before it (`deliver_batch!` also sets their message ids)
- `ResponseError` for a success response the gem can't read (invalid JSON, no `message_id` or `data`)

### Changed

- A `Retry-After` longer than `retry_max_delay` raises right away instead of retrying after `retry_max_delay`
- `Retry-After` is also honoured on a 503 (and on any 5xx that sends it), and may be an HTTP date;
  `retry_after` moved to `ApiError`
- A 409 for an idempotent request that is still in progress (`concurrent_idempotent_requests`) is retried with the
  same key
- Tags with a blank value are left out, as Lettermint rejects them
- `message_html` and `message_text` return UTF-8 strings, converted from the response charset when given
- `inspect` of the configuration, HTTP client, delivery method and webhook verifier shows tokens and the
  webhook secret as `[REDACTED]`

### Fixed

- An address Mail can't parse (e.g. `jan@@example.com`) raised `NoMethodError`; it now raises
  `InvalidMessageError`
- Any Excon error is raised as `ConnectionError` and invalid JSON as `ResponseError`, with the original as `cause`
- `Webhook::Verifier#verify!` with no headers raised `NoMethodError`; it now raises `WebhookVerificationError`
  (`:signature_header_missing`)
- `base64` is a declared dependency (a bundled gem since Ruby 3.4)
- The release workflow runs the specs in a job without an OIDC token and pins its actions to commits

## [0.1.0] - 2026-12-22

### Added

- ActionMailer and Mail delivery method `:lettermint` with metadata, tags, routes (and a `message_stream` mapping),
  custom headers, attachments and inline images
- Lettermint's message id on the delivered mail (`lettermint_message_id`, `X-LM-Message-Id`)
- Batch delivery in requests of 500
- Sending API client with idempotency keys on every send
- Team API client for messages (list, details, HTML, text, source, events) and suppressions (list, add, remove),
  with lazy cursor pagination
- Webhook verification (HMAC-SHA256, delivery timestamp, tolerance) and typed events with a normalised status
- Error classes per HTTP status, retries with backoff on timeouts, 429 and 5xx
