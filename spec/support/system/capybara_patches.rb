# frozen_string_literal: true

# Monkey patches for the Capybara/Playwright drivers used in system specs. The
# target classes are loaded at boot (capybara-playwright-driver, playwright),
# so these prepends run safely at load time.

module IgnoreServerCapturedErrors
  def raise_server_error!
    super
  rescue EOFError, Errno::ECONNRESET, Errno::EPIPE, Errno::ENOTCONN
    # Ignore these exceptions - caused by client. Handled by the app server in dev/prod
  end
end

Capybara::Session.class_eval { prepend IgnoreServerCapturedErrors }

module CapybaraTimeoutExtension
  class CapybaraTimedOut < StandardError
    attr_reader :cause

    def initialize(wait_time, cause)
      @cause = cause
      super "This spec passed, but capybara waited for the full wait duration (#{wait_time}s) at least once. " +
              "This will slow down the test suite. " +
              "Beware of negating the result of RSpec matchers."
    end
  end

  def synchronize(seconds = nil, errors: nil)
    return super if session.synchronized # Nested synchronize. We only want our logic on the outermost call.

    mb_behind = nil

    begin
      super
    rescue StandardError => e
      raise unless catch_error?(e, errors) && seconds != 0

      # On timeout, give a pending MessageBus publish one chance to land,
      # then retry the matcher once. Cap the retry's wait so the original
      # wait + flush + retry can't blow PER_SPEC_TIMEOUT_SECONDS.
      if mb_behind.nil? && MessageBusTestSync.pending?
        mb_behind = MessageBusTestSync.flush!(session, timeout: 2)
        seconds = 5
        retry
      end

      warn "[MessageBusTestSync] client never caught up on: #{mb_behind.inspect}" if mb_behind&.any?

      # This error will only have been raised if the timer expired
      effective_seconds =
        [nil, true].include?(seconds) ? session_options.default_max_wait_time : seconds
      timeout_error = CapybaraTimedOut.new(effective_seconds, e)
      if RSpec.current_example
        # Store timeout for later, we'll only raise it if the test otherwise passes
        RSpec.current_example.metadata[:_capybara_timeout_exception] ||= timeout_error

        if RSpec.current_example.metadata[:dump_threads_on_failure]
          RSpec.current_example.metadata[:_capybara_server_threads_backtraces] = Thread
            .list
            .reduce([]) { |array, thread| array << thread.backtrace }
            .uniq
        end

        raise # re-raise original error
      else
        # Outside an example... maybe a `before(:all)` hook?
        raise timeout_error
      end
    end
  end

  # Appends the server-thread backtraces captured above (for
  # `dump_threads_on_failure` specs) to a failure-output buffer.
  def self.append_server_thread_backtraces(lines, backtraces)
    lines << "~~~~~~~ SERVER THREADS BACKTRACES ~~~~~~~"

    backtraces.each_with_index do |backtrace, index|
      lines << "\n" if index != 0
      backtrace.each { |line| lines << line }
    end

    lines << "~~~~~~~ END SERVER THREADS BACKTRACES ~~~~~~~"
    lines << "\n"
  end
end

Capybara::Node::Base.prepend(CapybaraTimeoutExtension)

module CapybaraPlaywrightSettlement
  def evaluate_client_settled(timeout_ms)
    @touched = true

    # The result is a primitive, so there is no need to fetch and unwrap a JS handle.
    driver.with_playwright_page do |page|
      page.capybara_current_frame.evaluate(<<~JS, arg: timeout_ms)
        async (timeoutMs) => {
          try {
            return await window.clientSettled?.(timeoutMs);
          } catch (error) {
            return error.message;
          }
        }
      JS
    end
  end
end

Capybara::Session.prepend(CapybaraPlaywrightSettlement)

module CapybaraPlaywrightBasePatch
  private

  def execute_async_client_settled_script
    session = @driver.send(:session)
    result = session.evaluate_client_settled(Capybara.default_max_wait_time * 1000)
    raise result if result.is_a? String
  end

  def wait_for_client_settled(method_name)
    if ENV["CAPYBARA_PLAYWRIGHT_DEBUG_CLIENT_SETTLED"].present?
      now = Time.now.to_f
      puts "[#{now}] #{method_name}: START"
      execute_async_client_settled_script
      puts "[#{Time.now.to_f}] #{method_name}: END IN #{Time.now.to_f - now}"
    else
      execute_async_client_settled_script
    end
  end
end

module CapybaraPlaywrightNodePatch
  include CapybaraPlaywrightBasePatch

  NODE_METHODS_TO_PATCH = %i[
    click
    right_click
    double_click
    send_keys
    hover
    drag_to
    scroll_by
    scroll_to
    trigger
    set
    select_option
    unselect_option
  ]

  NODE_METHODS_TO_PATCH.each do |method_name|
    define_method(method_name) do |*args, **options|
      result = super(*args, **options)
      wait_for_client_settled(method_name)
      result
    end
  end
end

module CapybaraPlaywrightBrowserPatch
  include CapybaraPlaywrightBasePatch

  METHODS_TO_PATCH = %i[go_back go_forward refresh resize_window_to]

  def visit(path)
    TestTelemetry.time(:visit) do
      response = super
      next response if plain_text_sign_in_response?(path, response)

      wait_for_ember_boot
      wait_for_client_settled(:visit)
      response
    end
  end

  METHODS_TO_PATCH.each do |method_name|
    define_method(method_name) do |*args, **options|
      result = super(*args, **options)
      wait_for_ember_boot
      wait_for_client_settled(method_name)
      result
    end
  end

  private

  def plain_text_sign_in_response?(url, response)
    return false unless response&.headers&.fetch("content-type", "")&.start_with?("text/plain;")
    return false if response.request.redirected_from

    uri = Addressable::URI.parse(url)
    uri.query == "redirect=false" && uri.path.match?(%r{/session/[^/]+/become\.json\z})
  end

  # `<discourse-assets>` is only present on Ember pages; `ember-application`
  # is added to the root element (`#main`) once Ember mounts.
  def wait_for_ember_boot
    session = @driver.send(:session)
    return if session.has_no_css?("discourse-assets", wait: 0, visible: :all)
    session.assert_selector("#main.ember-application", visible: :all)
  end
end

Capybara::Playwright::Node.prepend(CapybaraPlaywrightNodePatch)
Capybara::Playwright::Browser.prepend(CapybaraPlaywrightBrowserPatch)

module PlaywrightErrorPatch
  def message
    msg = super
    if msg.include?("Please run the following command to download new browsers:")
      replacement = "pnpm playwright-install"
      msg.sub("playwright install".ljust(replacement.size), replacement)
    else
      msg
    end
  end
end
Playwright::Error.prepend(PlaywrightErrorPatch)

module PlaywrightSoftReset
  RESET_STORAGE_TYPES = "all"
  private_constant :RESET_STORAGE_TYPES

  module Browser
    # Why the last `soft_reset!` kept or discarded the page, for telemetry.
    attr_reader :reset_outcome

    def create_browser_context
      # Each example registering a service worker that the soft reset then
      # force-clears caused mass spec timeouts on CI. The exact cause requires
      # further investigation, but system specs currently do not rely on
      # service workers so blocking them is an acceptable trade-off.
      @page_options = { serviceWorkers: "block" }.merge(@page_options)
      TestTelemetry.count(:contexts_created)
      TestTelemetry
        .time(:context_create) { super }
        .tap do |browser_context|
          # Without a frame rate limit, a View Transition never advances and the page
          # stops rendering. Removing the API sends the app down its fallback path.
          if @playwright_browser.respond_to?(:unthrottled_frames?) &&
               @playwright_browser.unthrottled_frames?
            browser_context.add_init_script(
              script: "delete Document.prototype.startViewTransition;",
            )
          end
          # Keep this set until a hard reset, even if another context opens or closes.
          browser_context.on("download", ->(_download) { @context_downloaded = true })
          if PlaywrightPageReuse.enabled?
            browser_context.system_spec_track_context(permissions: @page_options[:permissions])
          end
        end
    end

    def soft_reset!
      contexts = @playwright_browser.contexts
      return hard_reset_required("contexts:#{contexts.size}") unless contexts.size == 1
      return hard_reset_required("download") if @context_downloaded

      context = contexts.first
      if PlaywrightPageReuse.enabled? && (dirty = context.system_spec_dirty_context)
        return hard_reset_required("dirty_context:#{dirty}")
      end

      previous_pages = context.pages
      if PlaywrightPageReuse.resetting_example?
        if previous_pages == [@playwright_page]
          return soft_reset_done("reused") if reuse_page(context, @playwright_page)

          # Even a failed landing can trigger an unload handler that opens a
          # window or starts a download. Recheck before taking the old path.
          if (reason = context_changed_after_landing(context, contexts))
            return hard_reset_required("after_landing:#{reason}")
          end
          previous_pages = context.pages
        else
          TestTelemetry.value(:reuse_failure, "pages:#{previous_pages.size}")
        end
      end

      TestTelemetry.time(:new_page) do
        new_page = TestTelemetry.time(:new_page_create) { create_page(context) }
        TestTelemetry.time(:new_page_close_previous) { previous_pages.each(&:close) }
        return hard_reset_required("fake_clock") if fake_clock_installed?(new_page)

        clear_storage(new_page)
        TestTelemetry.time(:new_page_clear_permissions) { context.clear_permissions }
        @playwright_page = new_page.tap(&:bring_to_front)
      end
      soft_reset_done("new_page")
    end

    private

    def create_page(context)
      super.tap do |page|
        if PlaywrightPageReuse.enabled? && context.respond_to?(:system_spec_track_context)
          page.system_spec_track_page(@driver.send(:session)&.server&.base_url)
        end
      end
    end

    def soft_reset_done(outcome)
      @reset_outcome = "soft:#{outcome}"
      true
    end

    def hard_reset_required(reason)
      @reset_outcome = "hard:#{reason}"
      false
    end

    def context_changed_after_landing(context, contexts)
      if @context_downloaded
        "download"
      elsif (dirty = context.system_spec_dirty_context)
        "dirty_context:#{dirty}"
      elsif @playwright_browser.contexts != contexts
        "contexts_changed"
      end
    end

    def reuse_page(context, page)
      failure = reuse_page_failure(context, page)
      TestTelemetry.value(:reuse_failure, failure) if failure
      failure.nil?
    end

    # Resets the page in place, returning why it could not be reused or nil.
    def reuse_page_failure(context, page)
      stage = "preflight"
      return "no_page" unless page
      if (reason = page.system_spec_unreusable_reason)
        return reason
      end
      return "blank_page" if page.url == "about:blank"
      return "heap_exhausted" if page.system_spec_heap_exhausted?

      stage = "landing"
      landing_url = page.system_spec_landing_url
      response =
        TestTelemetry.time(:reuse_landing) do
          page.goto(landing_url, waitUntil: "domcontentloaded", timeout: 750)
        end
      if (reason = landing_failure(context, page, response, landing_url))
        return "landing:#{reason}"
      end

      stage = "js_clear"
      cleared = TestTelemetry.time(:reuse_js_clear) { page.evaluate(<<~JS) }
        () => {
          sessionStorage.clear();
          window.name = "";
          return true;
        }
      JS
      return "js_clear:failed" unless cleared

      stage = "cdp_clear"
      clear_storage(page, reset_history: true)

      stage = "permissions"
      TestTelemetry.time(:reuse_clear_permissions) { context.system_spec_clear_granted_permissions }

      stage = "page_state"
      page.clear_console_messages
      page.clear_page_errors
      page.capybara_set_last_response(nil)
      page.capybara_reset_frames
      nil
    rescue Playwright::TimeoutError
      "#{stage}:timeout"
    rescue Playwright::Error => e
      "#{stage}:#{e.class.name.demodulize}"
    end

    def landing_failure(context, page, response, landing_url)
      if response&.status != 200
        "status:#{response&.status || "none"}"
      elsif page.url != landing_url
        "url_mismatch"
      elsif (reason = page.system_spec_unreusable_reason)
        reason
      elsif context.pages != [page]
        "pages:#{context.pages.size}"
      elsif @context_downloaded
        "download"
      elsif (dirty = context.system_spec_dirty_context)
        "dirty_context:#{dirty}"
      end
    end

    def fake_clock_installed?(pw_page)
      TestTelemetry.time(:new_page_fake_clock_check) do
        !pw_page.evaluate("() => setTimeout.toString()").include?("[native code]")
      end
    end

    def clear_storage(pw_page, reset_history: false)
      TestTelemetry.time(reset_history ? :reuse_cdp_clear : :new_page_cdp_clear) do
        cdp =
          if reset_history
            pw_page.system_spec_reset_session
          elsif PlaywrightPageReuse.enabled?
            pw_page.context.new_cdp_session(pw_page, system_spec_reset: true)
          else
            pw_page.context.new_cdp_session(pw_page)
          end
        # A normal navigation replaces the document, not the tab's back stack.
        cdp.send_message("Page.resetNavigationHistory") if reset_history
        cdp.send_message(
          "Storage.clearDataForOrigin",
          params: {
            origin: "*",
            storageTypes: RESET_STORAGE_TYPES,
          },
        )
      ensure
        cdp&.detach unless reset_history
      end
    end
  end

  module Driver
    def reset!
      started_at = TestTelemetry.now
      outcome = TestTelemetry.time(:driver_reset) { reset_with_outcome { super } }
      TestTelemetry.event(
        :driver_reset,
        outcome:,
        explicit: !TestTelemetry.within?(:teardown_reset),
        duration_s: TestTelemetry.now - started_at,
      )
    end

    private

    # Yields to the gem's hard reset when a soft reset isn't possible.
    def reset_with_outcome
      if (reason = soft_reset_disabled_reason)
        yield
        return "hard:#{reason}"
      end
      return "no_browser" unless @browser

      if callback_on_save_screenshot? && (screenshot = @browser.raw_screenshot)
        callback_on_save_screenshot(screenshot)
      end

      return @browser.reset_outcome if @browser.soft_reset!

      outcome = @browser.reset_outcome
      TestTelemetry.time(:hard_reset) { @browser.clear_browser_contexts }
      @browser = nil
      outcome
    end

    def soft_reset_enabled?
      soft_reset_disabled_reason.nil?
    end

    def soft_reset_disabled_reason
      if ENV["CAPYBARA_PLAYWRIGHT_SOFT_RESET"] == "0"
        "soft_reset_disabled"
      elsif callback_on_save_screenrecord?
        "screenrecord"
      elsif @callback_on_save_trace
        "trace"
      end
    end
  end
end

Capybara::Playwright::Browser.prepend(PlaywrightSoftReset::Browser)
Capybara::Playwright::Driver.prepend(PlaywrightSoftReset::Driver)
