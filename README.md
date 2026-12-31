# DataForStartups Ruby SDK

Official Ruby SDK for the [DataForStartups](https://dataforstartups.io) REST API.

- **Zero third-party runtime dependencies** (uses Ruby stdlib `net/http`, `json`, `uri`, `time`)
- **Ruby >= 3.1**
- Covers all 11 datasets

## Installation

Add it from the GitHub repo in your `Gemfile`, then run `bundle install`:

```ruby
gem "dataforstartups", git: "https://github.com/dataforstartups/ruby-sdk.git"
```

Or build it from source:

```bash
git clone https://github.com/dataforstartups/ruby-sdk.git
cd ruby-sdk
gem build dataforstartups.gemspec
gem install ./dataforstartups-*.gem
```

## Datasets

| Dataset | Schema family |
| --- | --- |
| `startup-directories`, `mcp-directories`, `design-directories`, `mac-app-directories` | `directory` |
| `x-launches` | `x_launch` |
| `startup-credits`, `oss-perks` | `perk` |
| `ambassador-programs` | `ambassador` |
| `founder-posts` | `post` |
| `ugc-posts` | `ugc` |
| `angel-investors` | `angel` |

The API can add more. A dataset, schema family, access value or error code that this SDK does not know arrives as its plain value.

## Rows a Month

| Plan | Rows a month |
| --- | --- |
| Free | 300 |
| Founder, Lifetime | 3,000 |
| Team | 10,000 |

- Every row you get counts, also one you got before. Filter first and set a limit.
- The Free plan gets 25 rows each of `founder-posts` and `ugc-posts` (`access` is `paid`). All other datasets are free within the 300 rows.
- Exports need a paid plan, and every row in the file counts. A link works for 15 minutes and 3 downloads.
- When the rows run out in the middle of a query, you get the ones that are left and a next cursor. The next call fails with `row_limit_reached`.

`DataForStartups::Datasets`, `DataForStartups::SchemaFamilies` and `DataForStartups::Access` have constants for these.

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

# Every page, row by row
rows = []
client.each_query_row("startup-credits", filters: { category: "cloud" }) do |row|
  rows << row
end
```

Rows count against your month, so take them in a block as above. If a later page fails, `rows` still has the ones before it. `each_query_row(...).to_a` drops them when it raises. Without a block you get an `Enumerator`, which asks for a page only when you need it.

### Create and download exports

```ruby
# Needs a paid plan. The link works for 15 minutes and 3 downloads.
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
- `DataForStartups::PaymentRequiredError` (`402`, exposes `#code`, `#checkout_url` and `#resets_at`)
- `DataForStartups::RateLimitError` (`429`, exposes `#retry_after_seconds`)
- `DataForStartups::NotFoundError` (`404`)
- `DataForStartups::InvalidRequestError` (`400`)

`#code` is the code the API sent, `#message` its sentence and `#status` the HTTP status.

HTTP 402 has two codes:

- `payment_required`: the Free plan does not include this. The checkout URL is where to upgrade.
- `row_limit_reached`: the rows of this month are used up, or an export has more rows than you have left. The reset time says when you get new ones. There is a checkout URL only if a bigger plan helps.

```ruby
begin
  client.query_dataset("angel-investors")
rescue DataForStartups::PaymentRequiredError => e
  puts e.message
  puts "New rows on #{e.resets_at}" if e.code == "row_limit_reached"
end
```

## Retries

The API allows 60 calls a minute. After that it answers `429` with `Retry-After: 60`.

Safe read requests (`GET` and `POST /v1/datasets/{dataset}/query`) retry up to `max_retries` (default `2`) on `429`, `502`, `503`, and `504`, honoring `Retry-After` (delta-seconds or HTTP-date). If `Retry-After` exceeds `max_retry_delay` (default `10.0` seconds), the client fails fast with `DataForStartups::RateLimitError`. `export_dataset` is never retried automatically.

## Development

```bash
(cd openapi && sha256sum -c contract.sha256)
ruby -Ilib:test test/client_test.rb
gem build dataforstartups.gemspec
bash scripts/check-contract.sh # compares openapi/openapi.json with the live API
```

## License

MIT License. Copyright (c) 2026 DataForStartups.
