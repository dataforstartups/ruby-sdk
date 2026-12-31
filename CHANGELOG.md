# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - 2026-12-31

Follows version 1.1.0 of the REST API.

### Added
- `DataForStartups::Datasets`, `SchemaFamilies` and `Access` with constants for all 11 datasets, 7 schema families and 2 access values.
- `#resets_at` on `PaymentRequiredError`. `#code` tells `row_limit_reached` from `payment_required`.
- `scripts/check-contract.sh` and a daily workflow that compare the pinned contract with the live API.

### Changed
- `PaymentRequiredError#code` is nil when the API sent no code. It was `payment_required` before.
- The README takes the rows of `each_query_row` in a block, because `.to_a` drops the ones it has when a later page fails.
- Export links work for 15 minutes and 3 downloads.
- The README installs from GitHub.

## [0.1.0] - 2026-12-23

### Added
- Initial release of the official `dataforstartups` Ruby SDK (Ruby >= 3.1, zero third-party runtime dependencies).
- `DataForStartups::Client` covering `list_datasets`, `describe_dataset`, `query_dataset`, `query_directories`, `each_query_row`, `export_dataset`, `download_export`, and `get_auth_providers`.
- Typed exception hierarchy (`Error`, `AuthenticationError`, `PaymentRequiredError`, `RateLimitError`, `NotFoundError`, `InvalidRequestError`) with token redaction.
- Automatic retry with `Retry-After` (delta-seconds and HTTP-date) and fail-fast delay capping for safe reads, with retries disabled for `export_dataset`.
- Pinned OpenAPI 3.1.0 contract (`openapi/openapi.json`) and SHA-256 digest verification (`openapi/contract.sha256`).
