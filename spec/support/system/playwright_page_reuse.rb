# frozen_string_literal: true

# Only the end-of-example reset can leave a warm document behind. Explicit
# Capybara resets inside an example still return a fresh, about:blank page.
module PlaywrightPageReuse
  def self.enabled?
    ENV["DISCOURSE_SYSTEM_TEST_REUSE_PAGE"] == "1"
  end

  # V8 postpones collecting earlier documents while memory is plentiful, so a
  # reused renderer grows by tens of MB per example. Replacing the tab frees it.
  def self.max_heap_bytes
    @max_heap_bytes ||=
      ENV.fetch("DISCOURSE_SYSTEM_TEST_REUSE_PAGE_HEAP_MB", "128").to_i * 1024 * 1024
  end

  def self.after_example(example)
    unless enabled? && SystemDrivers.use_headless_shell?(example) &&
             example.metadata[:allow_network].blank? && !example.exception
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
            system_spec_dirty_page!
          end
        end,
      )
      @system_spec_landing_url = "#{origin}#{BlockRequestsMiddleware::RESET_PAGE_PATH}"
    end

    def system_spec_reusable?
      @system_spec_landing_url && !@system_spec_dirty_page && !@system_spec_dialog_open &&
        !closed? && !opener
    end

    def system_spec_heap_exhausted?
      session = system_spec_reset_session
      session.send_message("Performance.enable") unless @system_spec_metrics_enabled
      @system_spec_metrics_enabled = true
      metrics = session.send_message("Performance.getMetrics")["metrics"]
      used = metrics.find { |metric| metric["name"] == "JSHeapUsedSize" }&.dig("value")
      used.to_i > PlaywrightPageReuse.max_heap_bytes
    end

    def system_spec_dirty_page!
      @system_spec_dirty_page = true if @system_spec_landing_url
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
        system_spec_dirty_page!
        super(*args, **kwargs, &block)
      end
    end

    def on(event, callback, system_spec_internal: false)
      system_spec_dirty_page! unless system_spec_internal
      super(event, callback)
    end

    def clock
      # Playwright's page clock is an alias for the context clock.
      context.system_spec_dirty_context!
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

    def system_spec_dirty_context!
      @system_spec_dirty_context = true if @system_spec_tracking_context
    end

    # These are context emulation settings, not document state.
    (PERSISTENT_API + %i[set_geolocation geolocation= set_offline offline= clock]).each do |name|
      define_method(name) do |*args, **kwargs, &block|
        system_spec_dirty_context!
        super(*args, **kwargs, &block)
      end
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
          target.system_spec_dirty_page!
        else
          system_spec_dirty_context!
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
