# frozen_string_literal: true

# Enable IRB console with autocompletion in debugger by default
ENV["RUBY_DEBUG_IRB_CONSOLE"] ||= "true" if ENV["RAILS_ENV"] != "production"

if ENV["DISCOURSE_DUMP_HEAP"] == "1"
  require "objspace"
  ObjectSpace.trace_object_allocations_start
end

require "rubygems"

# Set up gems listed in the Gemfile.
ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../../Gemfile", __FILE__)

require "bundler/setup" if File.exist?(ENV["BUNDLE_GEMFILE"])

if (ENV["DISABLE_BOOTSNAP"] != "1")
  begin
    require "bootsnap/setup"
  rescue LoadError
    # not a strong requirement
  end
end

# Parallel spec system
if ENV["RAILS_ENV"] == "test" && ENV["TEST_ENV_NUMBER"]
  n = ENV["TEST_ENV_NUMBER"].empty? ? 1 : ENV["TEST_ENV_NUMBER"].to_i

  require_relative "../lib/turbo_tests/worker_redis"
  redis = TurboTests::WorkerRedis.start(n:)

  ENV["DISCOURSE_REDIS_PORT"] = redis.port.to_s
  ENV["RAILS_DB"] = "discourse_test_#{n}"
end
