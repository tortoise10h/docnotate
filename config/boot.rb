ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__)

require "bundler/setup" # Set up gems listed in the Gemfile.
require "bootsnap/setup" # Speed up boot time by caching expensive operations.

begin
  require "dotenv"
  # Load .env before Rails parses `server` CLI options so ENV["PORT"] is visible to ServerCommand.
  Dotenv.load(File.expand_path("../.env", __dir__))
rescue LoadError
  # dotenv is only installed in development and test groups.
end
