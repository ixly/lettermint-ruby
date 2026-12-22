# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
