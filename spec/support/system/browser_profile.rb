# frozen_string_literal: true

require "socket"
require "tmpdir"

module SystemBrowserProfile
  # Each persistent context needs its own Chromium process and profile. The usual
  # single context keeps its compiled module cache across soft resets.
  class Browser
    attr_reader :browser_type

    def initialize(browser_type, launch_options)
      @browser_type = browser_type
      @launch_options = launch_options
      @profiles = {}
    end

    def new_context(**options)
      launch_options = SystemBrowserProfile.without_taken_debugging_port(@launch_options)
      profile = Dir.mktmpdir("discourse-system-browser-")
      context =
        TestTelemetry.time(:chromium_launch) do
          browser_type.launch_persistent_context(profile, **launch_options, **options)
        end
      SystemBrowserProfile.record_launch(context.browser, launch_options)
      @profiles[context] = profile
      cleanup = -> { remove_profile(context) }
      closing = false
      # The close event can arrive while Chromium is still writing its profile.
      # Let an explicit close finish before cleaning up. If it raises, only
      # clean up if Playwright has removed the context from the browser.
      context.define_singleton_method(:close) do |**close_options|
        return if closing

        closing = true
        begin
          super(**close_options)
        ensure
          closing = false
          cleanup.call if browser.contexts.none?(self)
        end
      end
      # Also handle browser exits outside an explicit close, including after a
      # close call that failed before the context was actually closed.
      context.once("close", -> { cleanup.call unless closing })
      # A browser can exit between the launch reply and listener registration.
      remove_profile(context) if context.browser.contexts.none?(context)
      context.pages.each(&:close)
      context
    rescue StandardError
      if context
        close_context(context)
      elsif profile
        FileUtils.rm_rf(profile)
      end
      raise
    end

    def contexts
      @profiles.keys.delete_if(&:closed?)
    end

    def unthrottled_frames?
      Array(@launch_options[:args]).include?(SystemDrivers::UNTHROTTLED_FRAMES_ARG)
    end

    def close
      contexts.each { |context| close_context(context) }
    end

    private

    def close_context(context)
      context.close if @profiles.key?(context) && !context.closed?
    rescue ::Playwright::TargetClosedError
      # A close event may already have arrived, or the connection may be gone.
      remove_profile(context)
    end

    def remove_profile(context)
      profile = @profiles.delete(context)
      FileUtils.rm_rf(profile) if profile
    end
  end
  private_constant :Browser

  def self.record_launch(browser, launch_options)
    TestTelemetry.count(:chromium_launches)
    TestTelemetry.emit_once(
      type: "browser",
      channel: launch_options[:channel],
      headless: launch_options[:headless],
      version: browser&.version,
      client_version: Playwright::VERSION,
      args: launch_options[:args],
    )
  end

  # Chromium hangs at launch if it can't bind the debugging port on IPv4 or IPv6
  # loopback. Playwright uses a pipe, so drop the port when another browser has it.
  def self.without_taken_debugging_port(options)
    port_arg = "--remote-debugging-port=#{CHROME_REMOTE_DEBUGGING_PORT}"
    return options if Array(options[:args]).exclude?(port_arg)

    TCPServer.new(CHROME_REMOTE_DEBUGGING_ADDRESS, CHROME_REMOTE_DEBUGGING_PORT.to_i).close
    options
  rescue Errno::EADDRINUSE
    options.merge(args: options[:args] - [port_arg])
  end

  module Launch
    def playwright_browser
      options = @browser_options.value
      if options[:channel] == :"chromium-headless-shell"
        return Browser.new(playwright_execution.playwright.chromium, options)
      end

      options = SystemBrowserProfile.without_taken_debugging_port(options)
      browser =
        TestTelemetry.time(:chromium_launch) do
          playwright_execution.playwright.send(@browser_type).launch(**options)
        end
      SystemBrowserProfile.record_launch(browser, options)
      browser
    end
  end
end

Capybara::Playwright::BrowserRunner::PlaywrightCreate.prepend(SystemBrowserProfile::Launch)
