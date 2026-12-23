# frozen_string_literal: true

require_relative "lib/dataforstartups/version"

Gem::Specification.new do |spec|
  spec.name = "dataforstartups"
  spec.version = DataForStartups::VERSION
  spec.authors = ["DataForStartups"]
  spec.email = ["support@dataforstartups.io"]

  spec.summary = "Official Ruby SDK for the DataForStartups REST API"
  spec.description = "Zero-dependency Ruby client for discovering, describing, querying, and exporting DataForStartups datasets."
  spec.homepage = "https://dataforstartups.io"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/dataforstartups/ruby-sdk"
  spec.metadata["changelog_uri"] = "https://github.com/dataforstartups/ruby-sdk/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir.glob("{lib,openapi}/**/*") + %w[LICENSE README.md CHANGELOG.md]
  spec.require_paths = ["lib"]
end
