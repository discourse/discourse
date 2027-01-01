# frozen_string_literal: true

if ENV["COVERAGE"]
  require "simplecov"
  if ENV["TEST_ENV_NUMBER"]
    SimpleCov.command_name "#{SimpleCov.command_name} #{ENV["TEST_ENV_NUMBER"]}"
  end
  SimpleCov.start "rails" do
    add_group "Libraries", %r{^/lib/(?!tasks).*$}
    add_group "Scripts", "script"
    add_group "Serializers", "app/serializers"
    add_group "Services", "app/services"
    add_group "Tasks", "lib/tasks"
  end
end

require "rubygems"
require "rbtrace" if RUBY_ENGINE == "ruby" && ENV["RBTRACE"] == "1"
require "fabrication"
require "mocha/api"
require "certified"
require "webmock/rspec"
require "rspec-html-matchers"
require "rspec-multi-mock"

require_relative "support/server_error_tracking"

ENV["RAILS_ENV"] ||= "test"
ENV["RACK_ENV"] ||= "test"
ENV["ENABLE_LOGSTASH_LOGGER"] ||= "1"
require File.expand_path("../../config/environment", __FILE__)
Discourse.singleton_class.prepend(RspecWarnExceptionCapture)

spec_files = RSpec.configuration.files_to_run
system_specs_requested = spec_files.any? { |file| file.match?(%r{(^|/)spec/system/}) }
request_specs_requested = spec_files.any? { |file| file.match?(%r{(^|/)spec/requests/}) }

if system_specs_requested || request_specs_requested
  require "rspec/rails"
else
  capybara_path = Gem::Specification.find_by_name("capybara").full_gem_path
  skipped_capybara_features =
    %w[capybara/rspec.rb capybara/rails.rb].map { |file| File.join(capybara_path, "lib", file) }
  skipped_capybara_features.reject! { |feature| $LOADED_FEATURES.include?(feature) }
  $LOADED_FEATURES.concat(skipped_capybara_features)
  begin
    require "rspec/rails"
  ensure
    skipped_capybara_features.each { |feature| $LOADED_FEATURES.delete(feature) }
  end
end

require "shoulda-matchers"
require "sidekiq/testing"

# The shoulda-matchers gem no longer detects the test framework
# you're using or mixes itself into that framework automatically.
Shoulda::Matchers.configure do |config|
  config.integrate do |with|
    with.test_framework :rspec
    with.library :active_record
    with.library :active_model
  end
end

# Requires supporting ruby files with custom matchers and macros, etc,
# in spec/support/ and its subdirectories.
system_support_files = [
  Rails.root.join("spec/support/system_helpers.rb").to_s,
  Rails.root.join("spec/support/theme_screenshot_marker.rb").to_s,
  *Dir[Rails.root.join("spec/support/system/**/*.rb")],
]

lazy_support_files = {
  DiscourseConnectHelpers:
    Rails.root.join("spec/support/discourse_connect_support_helpers.rb").to_s,
  FakeS3: Rails.root.join("spec/support/fake_s3.rb").to_s,
  ImageOrientationHelpers: Rails.root.join("spec/support/image_orientation_helpers.rb").to_s,
}
lazy_support_files.each { |constant, file| Object.autoload(constant, file) }

(
  Dir[Rails.root.join("spec/support/**/*.rb")] - system_support_files - lazy_support_files.values
).each { |f| require f }
Dir[Rails.root.join("spec/requests/examples/*.rb")].each { |f| require f }

if system_specs_requested
  Rails.configuration.x.system_test_debug_client_settled =
    RSpec.configuration.try(:system_test_debug_client_settled)
  require_relative "support/system/driver"
  system_support_files.each { |f| require f }
  Dir[Rails.root.join("spec/system/helpers/**/*.rb")].each { |f| require f }
  Dir[Rails.root.join("spec/system/page_objects/**/base.rb")].each { |f| require f }
  Dir[Rails.root.join("spec/system/page_objects/**/*_base.rb")].each { |f| require f }
  Dir[Rails.root.join("spec/system/page_objects/**/*.rb")].each { |f| require f }
end

require_relative "helpers/redis_snapshot_helper"
require_relative "helpers/example_count_announcer"

# Require plugin helpers at plugin/[plugin]/spec/plugin_helper.rb (includes symlinked plugins).
if ENV["LOAD_PLUGINS"] == "1"
  Dir[Rails.root.join("spec/fabricators/*.rb")].each { |f| require f }
  Dir[Rails.root.join("plugins/*/spec/plugin_helper.rb")].each { |f| require f }

  Dir[Rails.root.join("plugins/*/spec/support/**/*.rb")].sort.each { |f| require f }

  Dir[Rails.root.join("plugins/*/spec/fabricators/**/*.rb")].each { |f| require f }

  if system_specs_requested
    Dir[Rails.root.join("plugins/*/spec/system/page_objects/**/*.rb")].each { |f| require f }
  end
end

RSpec.configure do |config|
  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  # Default is :fork, but this causes problems if any miniracer context have started
  config.bisect_runner = :shell

  config.fail_fast = ENV["RSPEC_FAIL_FAST"] == "1"
  config.silence_filter_announcements = ENV["RSPEC_SILENCE_FILTER_ANNOUNCEMENTS"] == "1"
  ExampleCountAnnouncer.install(config)
  config.extend RedisSnapshotHelper
  config.extend SelectControlsHelpers
  config.include Helpers
  config.include MessageBus
  config.include RSpecHtmlMatchers
  config.include IntegrationHelpers, type: :request
  if system_specs_requested
    config.include SystemHelpers, type: :system
    config.include ThemeScreenshotMarker, type: :system
  end
  config.include DiscourseWebauthnIntegrationHelpers
  config.include SiteSettingsHelpers
  config.include SidekiqHelpers
  config.include UploadsHelpers
  config.include BackupsHelpers
  config.include OneboxHelpers
  config.include RemoteImageHelpers
  config.include ServiceMatchers
  config.include JsonApiKitMatchers, type: :resource
  config.include I18nHelpers
  config.include TimeHelpers
  config.include AuthHelpers
  config.include LoggingHelpers

  config.order = "random"
  config.infer_spec_type_from_file_location!

  # If you're not using ActiveRecord, or you'd prefer not to run each of your
  # examples within a transaction, remove the following line or assign false
  # instead of true.
  config.use_transactional_fixtures = true

  # Sometimes you may have a large string or object that you are comparing
  # with some expectation, and you want to see the full diff between actual
  # and expected without rspec truncating 90% of the diff. Setting the
  # max_formatted_output_length to nil disables this truncation completely.
  #
  # c.f. https://www.rubydoc.info/gems/rspec-expectations/RSpec/Expectations/Configuration#max_formatted_output_length=-instance_method
  if ENV["RSPEC_DISABLE_DIFF_TRUNCATION"]
    config.expect_with :rspec do |expectation|
      expectation.max_formatted_output_length = nil
    end
  end

  # If true, the base class of anonymous controllers will be inferred
  # automatically. This will be the default behavior in future versions of
  # rspec-rails.
  config.infer_base_class_for_anonymous_controllers = true

  # Shows more than one line of backtrace in case of an error or spec failure.
  config.full_cause_backtrace = false

  # Sometimes the backtrace is quite big for failing specs, this will
  # remove rspec/gem paths from the backtrace so it's easier to see the
  # actual application code that caused the failure.
  #
  # This behaviour is enabled by default, to include gems in
  # the backtrace set DISCOURSE_INCLUDE_GEMS_IN_RSPEC_BACKTRACE=1
  if ENV["DISCOURSE_INCLUDE_GEMS_IN_RSPEC_BACKTRACE"] != "1"
    config.backtrace_exclusion_patterns = [
      %r{/lib\d*/ruby/},
      %r{bin/},
      /gems/,
      %r{spec/spec_helper\.rb},
      %r{spec/rails_helper\.rb},
      %r{lib/rspec/(core|expectations|matchers|mocks)},
      %r{\A#{Regexp.escape(Rails.root.join("lib/turbo_tests").to_s)}/},
    ]
  end

  if system_specs_requested
    # Append after group setup so the clock freezes after the group's sign_in hook.
    config.on_example_group_definition do |group|
      group.descendants.each do |descendant|
        descendant.before(:each, type: :system) do |example|
          if example.example_group == descendant && (time = example.metadata[:time])
            freeze_time(time)
            BrowserTime.freeze(page, time)
          end
        end
      end
    end
  end

  config.before(:suite) do
    # Rebase the seeded DB settings as defaults, then swap in the in-memory provider.
    TestLocalProcessProvider.install!

    s3_system_test_urls = []
    if ENV["S3_SYSTEM_TEST_ENDPOINT"].present?
      s3_endpoint = URI(ENV.fetch("S3_SYSTEM_TEST_ENDPOINT"))
      s3_bucket_endpoint = s3_endpoint.dup
      s3_bucket_endpoint.host = "#{ENV.fetch("S3_SYSTEM_TEST_BUCKET")}.#{s3_endpoint.host}"
      s3_system_test_urls = [s3_endpoint.to_s, s3_bucket_endpoint.to_s]
    end

    WebMock.disable_net_connect!(allow_localhost: true, allow: s3_system_test_urls)

    # Prevents 500 errors for site setting URLs pointing to test.localhost in system specs.
    SiteIconManager.clear_cache!
  end

  config.after(:suite) { Downloads.clear } if system_specs_requested
  config.after(:suite) { Discourse.redis.flushdb }

  config.before(:each) { |example| TestSetup.test_setup(example.metadata[:type]) }

  # Match the request hostname to the value in `database.yml`
  config.before(:each, type: %i[request multisite system]) { host! "test.localhost" }

  config.before(:context, type: :system) { PrettyText.v8 }

  config.before(:each, type: :system) do |example|
    $system_browser_logger = nil
    SystemDrivers.preload_model_schemas!
    driven_by SystemDrivers.register!(example)

    setup_system_test

    BlockRequestsMiddleware.current_example_location = example.location
    if WarmSystemRuntime.enabled?
      BlockRequestsMiddleware.clear_warm_replay!
      WarmSystemRuntime.clear_soft_visit_unsafe!(page)
    end

    # Suppress the "Before you post, please select a category or tag" education
    # popup — it intercepts pointer events and makes system specs flaky when
    # they click things in the composer.
    SiteSetting.educate_until_posts = 0

    SystemArtifacts.start(page, example)

    page.driver.with_browser_page do |browser_page|
      $system_browser_logger =
        if WarmSystemRuntime.enabled?
          SystemBrowserLogger.attach(browser_page)
        else
          SystemBrowserLogger.new(browser_page)
        end

      if (tz = example.metadata[:timezone])
        BrowserTime.override_timezone(browser_page, tz)
      end
    end
  end

  config.before(:each, type: :system) { MessageBusTestSync.start }

  config.around(:each, type: :system) do |example|
    raise_on_deprecation = ENV["EMBER_RAISE_ON_DEPRECATION"]
    example.run
  ensure
    ENV["EMBER_RAISE_ON_DEPRECATION"] = raise_on_deprecation
  end

  config.before(:each, type: :system) do |example|
    EmberDeprecations.set_raise_on_deprecation!(example)
  end

  config.after(:each) do |example|
    if example.exception && RspecErrorTracker.exceptions.present?
      lines = (example.metadata[:extra_failure_lines] ||= +"")
      RspecErrorTracker.append_failure_dump(lines)
    end

    unfreeze_time
    ActionMailer::Base.deliveries.clear
    Scheduler::Defer.do_all_work
    clear_mocked_upcoming_change_metadata
    clear_mocked_upcoming_change_default_overrides
  end

  config.after(:each, type: :system) do |example|
    SystemArtifacts.stop(page, example)

    lines = example.metadata[:extra_failure_lines]

    if example.exception &&
         (backtraces = example.metadata[:_capybara_server_threads_backtraces]).present?
      CapybaraTimeoutExtension.append_server_thread_backtraces(lines, backtraces)
    end

    browser_logs = $system_browser_logger&.logs
    if $system_browser_logger && example.exception
      $system_browser_logger.append_failure_logs(lines, logs: browser_logs)
    end

    deprecation_error = EmberDeprecations.fatal_error(browser_logs)
    expect(deprecation_error).to be_nil, deprecation_error

    EmberDeprecations.record_counts(browser_logs, example.metadata)
    EmberDeprecations.record_details(browser_logs, example.metadata)

    if $system_browser_logger
      WarmSystemRuntime.with_safe_script do
        page.execute_script("if (typeof MessageBus !== 'undefined') { MessageBus.stop(); }")
      end
    end
  ensure
    # Block all incoming requests before resetting Capybara session which will wait for all requests to finish
    begin
      BlockRequestsMiddleware.block_requests!
      if TestTelemetry.enabled?
        sessions = Capybara.send(:session_pool).values
        TestTelemetry.value(:sessions, sessions.size)
        TestTelemetry.value(
          :touched_sessions,
          sessions.count { _1.instance_variable_get(:@touched) },
        )
      end
      TestTelemetry.time(:teardown_reset) do
        if $!.nil? && example.exception.nil? && $system_browser_logger &&
             SystemDrivers.reuse_page?(example) && page.server
          unless WarmSystemRuntime.enabled? && WarmSystemRuntime.try_warm_teardown(page, example)
            reset_url = "#{page.server.base_url}#{BlockRequestsMiddleware::RESET_PAGE_PATH}"
            reused = page.driver.with_page_reuse(reset_url:) { Capybara.reset_session! }
            TestTelemetry.value(:reused_page, reused)
          end
        else
          WarmSystemRuntime.mark_unparked!(page) if WarmSystemRuntime.enabled?
          Capybara.reset_session!
        end
      end
    ensure
      MessageBus.backend_instance.reset! # Clears all existing backlog from memory backend
    end
  end

  # Registered last so that, running in reverse order, it executes before the
  # teardown hook above. `MessageBusTestSync.stop` must come before the timeout
  # re-raise, otherwise the raise would skip it.
  config.after(:each, type: :system) do |example|
    TestTelemetry.mark_teardown
    MessageBusTestSync.stop

    # If test passed, but we had a capybara finder timeout, raise it now
    if example.exception.nil? &&
         (capybara_timeout_error = example.metadata[:_capybara_timeout_exception])
      raise capybara_timeout_error
    end
  end
end
