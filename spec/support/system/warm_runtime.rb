# frozen_string_literal: true

require "json"
require "uri"

module WarmSystemRuntime
  MAX_HEAP_BYTES = ENV["LOAD_PLUGINS"] == "0" ? 160 * 1024 * 1024 : 128 * 1024 * 1024

  @parked_sessions = {}
  @shell_csp_by_session = {}

  def self.enabled?
    ENV["DISCOURSE_WARM_SYSTEM_RUNTIME"] == "1"
  end

  def self.parked?(session)
    enabled? && @parked_sessions[session.object_id] == true
  end

  def self.mark_parked!(session)
    @parked_sessions[session.object_id] = true
  end

  def self.mark_unparked!(session)
    @parked_sessions.delete(session.object_id)
  end

  def self.record_shell_csp!(session)
    @shell_csp_by_session[session.object_id] = BlockRequestsMiddleware.last_html_csp_key
  end

  def self.shell_csp_for(session)
    @shell_csp_by_session[session.object_id] || ""
  end

  def self.origin_for(url)
    uri = URI.parse(url.to_s)
    return nil unless uri.scheme && uri.host

    default_port = uri.scheme == "https" ? 443 : 80
    port_part = uri.port && uri.port != default_port ? ":#{uri.port}" : ""
    "#{uri.scheme}://#{uri.host}#{port_part}"
  rescue URI::InvalidURIError
    nil
  end

  def self.resolve_same_origin_url(session, visit_uri)
    return nil unless session.server

    base_url = session.server.base_url
    base_origin = origin_for(base_url)
    return nil unless base_origin

    uri_str = visit_uri.to_s
    return nil if uri_str.empty?

    if uri_str.start_with?("/") && !uri_str.start_with?("//")
      "#{base_url}#{uri_str}"
    else
      return nil unless origin_for(uri_str) == base_origin
      uri_str
    end
  end

  def self.eval_async(driver, expression)
    result =
      driver.command(
        "Runtime.evaluate",
        { expression: expression, awaitPromise: true, returnByValue: true },
      )
    if (details = result["exceptionDetails"])
      msg = details.dig("exception", "description") || details["text"] || "js_exception"
      return { "_eval_error" => msg }
    end

    result.dig("result", "value")
  rescue StandardError => e
    { "_eval_error" => "#{e.class}:#{e.message}" }
  end

  def self.unsafe_for_warm?(driver)
    raw_page = driver.instance_variable_get(:@page)
    !raw_page || raw_page.reuse_unsafe || raw_page.clock || raw_page.routes
  end

  def self.soft_enabled?
    enabled? && ENV["LOAD_PLUGINS"] == "0"
  end

  def self.soft_eligible?(session, driver)
    return false unless soft_enabled?
    return false unless driver.respond_to?(:command)
    return false if unsafe_for_warm?(driver)
    return false if session.server.error

    example = RSpec.current_example
    if example &&
         (
           !SystemDrivers.reuse_page?(example) || example.metadata[:time] ||
             example.metadata[:timezone]
         )
      return false
    end

    sessions = Capybara.send(:session_pool).values
    return false if sessions.count { _1.instance_variable_get(:@touched) } > 1

    raw_page = driver.instance_variable_get(:@page)
    return false if raw_page.context_id != driver.instance_variable_get(:@context_id)

    origin = origin_for(session.server.base_url)
    origin && raw_page.reuse_origin == origin
  end

  def self.try_soft_sign_in(session, url)
    return nil unless soft_enabled? && !parked?(session)

    full_url = resolve_same_origin_url(session, url)
    return nil unless full_url

    driver = session.driver
    return nil unless soft_eligible?(session, driver)

    session.server.wait_for_pending_requests
    return nil if session.server.error

    result =
      eval_async(
        driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.softSignIn(#{full_url.to_json}) : { ok: false, reason: 'no_runtime' }",
      )

    if result.is_a?(Hash) && result["ok"] == true
      session.instance_variable_set(:@touched, true)
      mark_parked!(session)
      TestTelemetry.count(:warm_sign_in_hits)
      return result["status"], result["body"]
    end

    mark_unparked!(session)
    return nil if result.is_a?(Hash) && result["reason"] == "no_runtime"
    TestTelemetry.count(:warm_sign_in_misses)
    nil
  end

  def self.try_soft_visit(session, visit_uri)
    return nil unless soft_enabled? && !parked?(session)
    return nil if visit_uri.to_s.include?("/become.json")

    full_url = resolve_same_origin_url(session, visit_uri)
    return nil unless full_url

    driver = session.driver
    return nil unless soft_eligible?(session, driver)

    session.server.wait_for_pending_requests
    return nil if session.server.error

    expected_csp = shell_csp_for(session)
    result =
      eval_async(
        driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.softVisit(#{full_url.to_json}, #{expected_csp.to_json}) : { adopted: false, reason: 'no_runtime' }",
      )

    if result.is_a?(Hash) && result["adopted"] == true
      BlockRequestsMiddleware.clear_warm_replay!
      mark_unparked!(session)
      TestTelemetry.count(:warm_visit_hits)
      return :adopted, nil
    end

    mark_unparked!(session)
    return nil if result.is_a?(Hash) && result["reason"] == "no_runtime"
    TestTelemetry.count(:warm_visit_misses)
    reason =
      if result.is_a?(Hash)
        result["reason"] || result["_eval_error"] || "unknown"
      else
        "eval_failed"
      end
    TestTelemetry.value(:warm_visit_miss_reason, reason)
    final_url = result.is_a?(Hash) ? result["finalUrl"] : nil
    [:fallback, final_url]
  end

  def self.try_warm_sign_in(session, url)
    return nil unless parked?(session)

    full_url = resolve_same_origin_url(session, url)
    return nil unless full_url

    driver = session.driver
    return nil unless driver.respond_to?(:command)
    if unsafe_for_warm?(driver)
      mark_unparked!(session)
      return nil
    end

    result =
      eval_async(
        driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.signIn(#{full_url.to_json}) : { ok: false, reason: 'no_runtime' }",
      )

    if result.is_a?(Hash) && result["ok"] == true
      session.instance_variable_set(:@touched, true)
      TestTelemetry.count(:warm_sign_in_hits)
      return result["status"], result["body"]
    end

    mark_unparked!(session)
    TestTelemetry.count(:warm_sign_in_misses)
    nil
  end

  def self.try_warm_visit(session, visit_uri)
    return nil unless parked?(session)

    full_url = resolve_same_origin_url(session, visit_uri)
    if !full_url
      mark_unparked!(session)
      return nil
    end

    driver = session.driver
    if !driver.respond_to?(:command) || unsafe_for_warm?(driver)
      mark_unparked!(session)
      return nil
    end

    expected_csp = shell_csp_for(session)
    result =
      eval_async(
        driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.warmVisit(#{full_url.to_json}, #{expected_csp.to_json}) : { adopted: false, reason: 'no_runtime' }",
      )

    if result.is_a?(Hash) && result["adopted"] == true
      BlockRequestsMiddleware.clear_warm_replay!
      mark_unparked!(session)
      TestTelemetry.count(:warm_visit_hits)
      return :adopted, nil
    end

    mark_unparked!(session)
    TestTelemetry.count(:warm_visit_misses)
    reason =
      if result.is_a?(Hash)
        result["reason"] || result["_eval_error"] || "unknown"
      else
        "eval_failed"
      end
    TestTelemetry.value(:warm_visit_miss_reason, reason)
    final_url = result.is_a?(Hash) ? result["finalUrl"] : nil
    [:fallback, final_url]
  end

  def self.try_warm_teardown(session, example)
    return fallback(session, "disabled") unless enabled?
    return fallback(session, "exception") if example.exception
    return fallback(session, "reuse_page_false") unless SystemDrivers.reuse_page?(example)
    return fallback(session, "no_server") unless session.server
    return fallback(session, "time_metadata") if example.metadata[:time]
    return fallback(session, "timezone_metadata") if example.metadata[:timezone]

    sessions = Capybara.send(:session_pool).values
    touched_count = sessions.count { _1.instance_variable_get(:@touched) }
    return fallback(session, "touched_sessions:#{touched_count}") if touched_count != 1

    driver = session.driver
    return fallback(session, "unsupported_driver") unless driver.respond_to?(:command)

    raw_page = driver.instance_variable_get(:@page)
    return fallback(session, "no_page") unless raw_page
    return fallback(session, "reuse_unsafe") if raw_page.reuse_unsafe
    return fallback(session, "page_clock") if raw_page.clock
    return fallback(session, "page_routes") if raw_page.routes
    if raw_page.context_id != driver.instance_variable_get(:@context_id)
      return fallback(session, "context_mismatch")
    end

    origin = origin_for(session.server.base_url)
    return fallback(session, "origin_mismatch") if !origin || raw_page.reuse_origin != origin
    return fallback(session, "multiple_pages") unless driver.send(:sole_browser_page?)

    session.server.wait_for_pending_requests
    return fallback(session, "server_error") if session.server.error

    result =
      eval_async(
        driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.teardown() : { ok: false, reason: 'no_runtime' }",
      )
    unless result.is_a?(Hash) && result["ok"] == true
      reason =
        if result.is_a?(Hash)
          result["reason"] || result["_eval_error"] || "teardown_failed"
        else
          "teardown_eval_failed"
        end
      return fallback(session, reason)
    end

    used_heap = driver.command("Runtime.getHeapUsage").fetch("usedSize")
    if used_heap > MAX_HEAP_BYTES
      driver.command("HeapProfiler.collectGarbage")
      used_heap = driver.command("Runtime.getHeapUsage").fetch("usedSize")
    end
    return fallback(session, "heap_limit:#{used_heap}") if used_heap > MAX_HEAP_BYTES

    context_id = driver.instance_variable_get(:@context_id)
    driver.send(:clear_example_state)
    driver.command(
      "Storage.clearDataForOrigin",
      {
        origin: origin,
        storageTypes: "indexeddb,cache_storage,service_workers,websql,file_systems",
      },
    )
    driver.command("Storage.clearCookies", { browserContextId: context_id }.compact, browser: true)
    driver.command("Page.resetNavigationHistory")
    driver.command("Runtime.discardConsoleEntries")

    session.server.reset_error!
    session.instance_variable_set(:@touched, false)
    BlockRequestsMiddleware.clear_warm_replay!

    mark_parked!(session)
    TestTelemetry.value(:reused_ember, true)
    TestTelemetry.value(:reused_page, true)
    true
  rescue StandardError => e
    fallback(session, "error:#{e.class}:#{e.message}")
  end

  def self.fallback(session, reason)
    mark_unparked!(session)
    BlockRequestsMiddleware.clear_warm_replay!
    TestTelemetry.value(:reused_ember, false)
    TestTelemetry.value(:warm_fallback_reason, reason)
    false
  end

  module CapybaraSessionVisitPatch
    def visit(visit_uri)
      if WarmSystemRuntime.enabled?
        if WarmSystemRuntime.parked?(self)
          raise_server_error!
          @touched = true

          status, final_url = WarmSystemRuntime.try_warm_visit(self, visit_uri)
          if status == :adopted
            raise_server_error!
            return nil
          end

          target =
            if final_url && WarmSystemRuntime.resolve_same_origin_url(self, final_url)
              final_url
            else
              BlockRequestsMiddleware.clear_warm_replay!
              visit_uri
            end

          result = super(target)
          WarmSystemRuntime.record_shell_csp!(self)
          return result
        end

        if @touched
          raise_server_error!
          status, final_url = WarmSystemRuntime.try_soft_visit(self, visit_uri)
          if status == :adopted
            raise_server_error!
            return nil
          elsif status == :fallback
            target =
              if final_url && WarmSystemRuntime.resolve_same_origin_url(self, final_url)
                final_url
              else
                BlockRequestsMiddleware.clear_warm_replay!
                visit_uri
              end
            result = super(target)
            WarmSystemRuntime.record_shell_csp!(self)
            return result
          end
        end

        result = super(visit_uri)
        WarmSystemRuntime.record_shell_csp!(self)
        return result
      end

      super
    end
  end
end

Capybara::Session.prepend(WarmSystemRuntime::CapybaraSessionVisitPatch)
