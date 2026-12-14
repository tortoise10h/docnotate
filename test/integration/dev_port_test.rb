require "test_helper"
require "rails/command"
require "rails/commands/server/server_command"
require "tmpdir"

class DevPortTest < ActiveSupport::TestCase
  setup do
    @orig_port = ENV["PORT"]
  end

  teardown do
    if @orig_port
      ENV["PORT"] = @orig_port
    else
      ENV.delete("PORT")
    end
  end

  test "dotenv loads PORT from .env when ENV['PORT'] is unset" do
    ENV.delete("PORT")

    Dir.mktmpdir do |dir|
      env_file = File.join(dir, ".env")
      File.write(env_file, "PORT=3535\n")
      Dotenv.load(env_file)

      assert_equal "3535", ENV["PORT"]
    end
  end

  test "dotenv does not overwrite existing ENV['PORT']" do
    ENV["PORT"] = "4000"

    Dir.mktmpdir do |dir|
      env_file = File.join(dir, ".env")
      File.write(env_file, "PORT=3535\n")
      Dotenv.load(env_file)

      assert_equal "4000", ENV["PORT"]
    end
  end

  test "ServerCommand resolves port with precedence CLI > ENV['PORT'] > default 3000" do
    ENV.delete("PORT")
    assert_equal 3000, Rails::Command::ServerCommand.new([], []).server_options[:Port]

    ENV["PORT"] = "3535"
    assert_equal 3535, Rails::Command::ServerCommand.new([], []).server_options[:Port]
    assert_equal 4567, Rails::Command::ServerCommand.new([], [ "-p", "4567" ]).server_options[:Port]
    assert_equal 4568, Rails::Command::ServerCommand.new([], [ "--port", "4568" ]).server_options[:Port]
  end
end
