# DataForStartups Ruby SDK

Official Ruby SDK for the [DataForStartups](https://dataforstartups.io) REST API.

- **Zero third-party runtime dependencies** (uses Ruby stdlib `net/http`, `json`, `uri`, `time`)
- **Ruby >= 3.1**
- Covers all 7 datasets (`startup-directories`, `mcp-directories`, `design-directories`, `mac-app-directories`, `x-launches`, `startup-credits`, `oss-perks`) across the `directory`, `x_launch`, and `perk` schema families

## Installation

Add to your `Gemfile`:

```ruby
gem "dataforstartups"
```

Or install directly:

```bash
gem install dataforstartups
```

## Authentication

Pass a Bearer token directly or set one of the supported environment variables (`DATAFORSTARTUPS_API_KEY`, `DFS_TOKEN`, or `DATAFORSTARTUPS_TOKEN`):

```ruby
require "dataforstartups"

client = DataForStartups::Client.new(token: ENV.fetch("DATAFORSTARTUPS_API_KEY"))
```

## Usage

### List and describe datasets

```ruby
datasets = client.list_datasets
schema = client.describe_dataset("startup-directories")
```

### Query rows and paginate

```ruby
page = client.query_dataset(
  "startup-directories",
  filters: { cost: "free", status: "live", requires_backlink: false },
  sort: "last_verified",
  limit: 25
)

# Convenience helper for directory datasets (defaults to "startup-directories")
dirs = client.query_directories(filters: { cost: "free" }, limit: 10)

# Auto-paginate across all pages (block or Enumerator)
client.each_query_row("startup-credits", filters: { category: "cloud" }) do |row|
  puts "#{row["provider"]}: #{row["value_usd"]}"
end

all_rows = client.each_query_row("oss-perks").to_a
```

### Create and download exports

```ruby
export = client.export_dataset("startup-directories", format: "csv", filters: { cost: "free" })
csv_text = client.download_export(export["url"])
```

### Inspect enabled auth providers

```ruby
providers = client.get_auth_providers
# => { "email_otp" => true, "google" => true, "github" => true }
```

## Error Handling

All API errors inherit from `DataForStartups::Error` and never include your Bearer token or `Authorization` header:

- `DataForStartups::AuthenticationError` (`401`, `403`)
- `DataForStartups::PaymentRequiredError` (`402`, exposes `#checkout_url`)
- `DataForStartups::RateLimitError` (`429`, exposes `#retry_after_seconds`)
- `DataForStartups::NotFoundError` (`404`)
- `DataForStartups::InvalidRequestError` (`400`)

## Retries

Safe read requests (`GET` and `POST /v1/datasets/{dataset}/query`) retry up to `max_retries` (default `2`) on `429`, `502`, `503`, and `504`, honoring `Retry-After` (delta-seconds or HTTP-date). If `Retry-After` exceeds `max_retry_delay` (default `10.0` seconds), the client fails fast with `DataForStartups::RateLimitError`. `export_dataset` is never retried automatically.

## Development

```bash
(cd openapi && sha256sum -c contract.sha256)
ruby -Ilib:test test/client_test.rb
gem build dataforstartups.gemspec
```

## License

MIT License. Copyright (c) 2026 DataForStartups.
