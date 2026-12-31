# frozen_string_literal: true

module DataForStartups
  # Datasets the API has today. Every method takes a plain string, so newer ones work too.
  module Datasets
    STARTUP_DIRECTORIES = "startup-directories"
    MCP_DIRECTORIES = "mcp-directories"
    DESIGN_DIRECTORIES = "design-directories"
    MAC_APP_DIRECTORIES = "mac-app-directories"
    X_LAUNCHES = "x-launches"
    STARTUP_CREDITS = "startup-credits"
    OSS_PERKS = "oss-perks"
    AMBASSADOR_PROGRAMS = "ambassador-programs"
    FOUNDER_POSTS = "founder-posts"
    UGC_POSTS = "ugc-posts"
    ANGEL_INVESTORS = "angel-investors"
  end

  # Values of "schema_family". Datasets of one family have the same fields.
  module SchemaFamilies
    DIRECTORY = "directory"
    X_LAUNCH = "x_launch"
    PERK = "perk"
    AMBASSADOR = "ambassador"
    POST = "post"
    UGC = "ugc"
    ANGEL = "angel"
  end

  # Values of "access".
  module Access
    # Open to every plan, within its rows of the month.
    FREE = "free"
    # The Free plan gets 25 rows.
    PAID = "paid"
  end
end
