# frozen_string_literal: true

# Only the end-of-example reset can leave a warm document behind. Explicit
# Capybara resets inside an example still return a fresh, about:blank page.
module PlaywrightPageReuse
  def self.enabled?
    SystemDrivers.playwright_benchmark?
  end

  # V8 postpones collecting earlier documents while memory is plentiful, so a
  # reused renderer grows by tens of MB per example. Replacing the tab frees it.
  def self.max_heap_bytes
    @max_heap_bytes ||=
      ENV.fetch("DISCOURSE_SYSTEM_TEST_REUSE_PAGE_HEAP_MB", "128").to_i * 1024 * 1024
  end

  def self.after_example(example)
    if (reason = ineligible_reason(example))
      TestTelemetry.value(:reuse_ineligible, reason)
      return yield
    end

    previous = Thread.current[:system_spec_reuse_page]
    begin
      Thread.current[:system_spec_reuse_page] = true
      yield
    ensure
      Thread.current[:system_spec_reuse_page] = previous
    end
  end

  def self.resetting_example?
    Thread.current[:system_spec_reuse_page]
  end

  def self.ineligible_reason(example)
    if !enabled?
      "disabled"
    elsif !SystemDrivers.use_headless_shell?(example)
      "not_headless_shell"
    elsif example.metadata[:allow_network].present?
      "allow_network"
    elsif example.exception
      "failed_example"
    end
  end
  private_class_method :ineligible_reason

  # Both objects can install callbacks for future documents, change request
  # handling, or change Playwright defaults without touching the document.
  PERSISTENT_API = %i[
    add_init_script
    expose_binding
    expose_function
    route
    route_from_har
    route_web_socket
    set_default_timeout
    default_timeout=
    set_default_navigation_timeout
    default_navigation_timeout=
    set_extra_http_headers
    extra_http_headers=
    on
    once
    off
  ].freeze
  private_constant :PERSISTENT_API

  module Page
    attr_accessor :system_spec_logger, :system_spec_dialog_open
    attr_reader :system_spec_landing_url

    def system_spec_track_page(origin)
      return unless origin

      on(
        "framenavigated",
        ->(frame) do
          url = frame.url
          # Navigating the landing only clears this origin's sessionStorage.
          unless url.empty? || %w[about:blank about:srcdoc].include?(url) ||
                   url.start_with?("#{origin}/")
            system_spec_dirty_page!(:origin_escape)
          end
        end,
      )
      @system_spec_landing_url = "#{origin}#{BlockRequestsMiddleware::RESET_PAGE_PATH}"
    end

    def system_spec_reusable?
      system_spec_unreusable_reason.nil?
    end

    def system_spec_unreusable_reason
      if !@system_spec_landing_url
        "untracked_page"
      elsif @system_spec_dirty_page
        "dirty_page:#{@system_spec_dirty_page}"
      elsif @system_spec_dialog_open
        "dialog_open"
      elsif closed?
        "page_closed"
      elsif opener
        "has_opener"
      end
    end

    def system_spec_heap_exhausted?
      used =
        TestTelemetry.time(:reuse_heap_query) do
          session = system_spec_reset_session
          session.send_message("Performance.enable") unless @system_spec_metrics_enabled
          @system_spec_metrics_enabled = true
          metrics = session.send_message("Performance.getMetrics")["metrics"]
          heap = metrics.find { |metric| metric["name"] == "JSHeapUsedSize" }
          heap.to_h["value"].to_i
        end
      TestTelemetry.value(:js_heap_used_bytes, used)
      used > PlaywrightPageReuse.max_heap_bytes
    end

    # Keeps the first API that made the page unsafe to reuse.
    def system_spec_dirty_page!(reason)
      @system_spec_dirty_page ||= reason if @system_spec_landing_url
    end

    # These affect the target rather than the current document: the viewport,
    # media, action handlers, diagnostic sessions and held keys/buttons.
    (
      PERSISTENT_API - [:on] +
        %i[
          set_viewport_size
          viewport_size=
          emulate_media
          add_locator_handler
          start_js_coverage
          start_css_coverage
          screencast
          keyboard
          mouse
        ]
    ).each do |name|
      define_method(name) do |*args, **kwargs, &block|
        system_spec_dirty_page!(name)
        super(*args, **kwargs, &block)
      end
    end

    def on(event, callback, system_spec_internal: false)
      system_spec_dirty_page!(:on) unless system_spec_internal
      super(event, callback)
    end

    def clock
      # Playwright's page clock is an alias for the context clock.
      context.system_spec_dirty_context!(:clock)
      super
    end

    def system_spec_reset_session
      # Playwright disposes page-target CDP sessions when the target closes.
      @system_spec_reset_session ||= context.new_cdp_session(self, system_spec_reset: true)
    end

    def capybara_set_last_response(response)
      return if @system_spec_landing_url && response&.url == @system_spec_landing_url
      super
    end
  end

  # Closing just the tab won't undo changes to the browser context itself.
  module Context
    attr_reader :system_spec_dirty_context

    def system_spec_track_context(permissions:)
      on("dialog", ->(dialog) { dialog.page&.system_spec_dialog_open = true })
      on("dialogclosed", ->(dialog) { dialog.page&.system_spec_dialog_open = false })
      @system_spec_permissions_granted = permissions.present?
      @system_spec_tracking_context = true
    end

    # Keeps the first API that made the context unsafe to keep.
    def system_spec_dirty_context!(reason)
      @system_spec_dirty_context ||= reason if @system_spec_tracking_context
    end

    # These are context emulation settings, not document state.
    (PERSISTENT_API + %i[set_geolocation geolocation= offline= clock]).each do |name|
      define_method(name) do |*args, **kwargs, &block|
        system_spec_dirty_context!(name)
        super(*args, **kwargs, &block)
      end
    end

    def set_offline(value = nil, offline: value)
      system_spec_dirty_context!(:set_offline)
      super(offline)
    end

    def grant_permissions(...)
      @system_spec_permissions_granted = true
      super
    end

    def clear_permissions
      super
      @system_spec_permissions_granted = false
    end

    def system_spec_clear_granted_permissions
      clear_permissions if @system_spec_permissions_granted
    end

    def new_cdp_session(target, system_spec_reset: false)
      unless system_spec_reset
        if target.is_a?(Playwright::Page)
          target.system_spec_dirty_page!(:new_cdp_session)
        else
          system_spec_dirty_context!(:new_cdp_session)
        end
      end
      super(target)
    end
  end

  if enabled?
    Playwright::Page.prepend(Page)
    Playwright::BrowserContext.prepend(Context)
  end
end
