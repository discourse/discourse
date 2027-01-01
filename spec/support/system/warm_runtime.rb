# frozen_string_literal: true

require "json"
require "uri"

module WarmSystemRuntime
  MAX_HEAP_BYTES = ENV["LOAD_PLUGINS"] == "0" ? 160 * 1024 * 1024 : 128 * 1024 * 1024

  @parked_sessions = {}
  @shell_info_by_session = {}
  @soft_visit_unsafe_sessions = {}
  @in_safe_script = false

  def self.enabled?
    ENV["DISCOURSE_WARM_SYSTEM_RUNTIME"] == "1"
  end

  def self.in_safe_script?
    @in_safe_script == true
  end

  def self.with_safe_script
    prev = @in_safe_script
    @in_safe_script = true
    yield
  ensure
    @in_safe_script = prev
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

  def self.mark_soft_visit_unsafe!(session)
    @soft_visit_unsafe_sessions[session.object_id] = true
  end

  def self.clear_soft_visit_unsafe!(session)
    @soft_visit_unsafe_sessions.delete(session.object_id)
  end

  def self.soft_visit_unsafe?(session)
    @soft_visit_unsafe_sessions[session.object_id] == true
  end

  def self.js_bearing_plugins
    @js_bearing_plugins ||=
      Discourse.plugins.select { |plugin| plugin.js_asset_exists? || plugin.extra_js_asset_exists? }
  end

  def self.runtime_fingerprint
    plugins = js_bearing_plugins.select(&:enabled?).map(&:name).sort
    [plugins, SiteSetting.default_theme_id, SiteSetting.default_locale]
  end

  def self.record_shell_csp!(session)
    driver = session.driver
    shell_id =
      if driver.respond_to?(:command)
        val =
          eval_async(
            driver,
            "window.__discourseWarmRuntime?.shellId ?? window.__discourseWarmShellId ?? null",
          )
        val.is_a?(String) ? val : nil
      end
    @shell_info_by_session[session.object_id] = {
      csp: BlockRequestsMiddleware.last_html_csp_key,
      shell_id: shell_id,
      fingerprint: runtime_fingerprint,
    }
  end

  def self.finish_cold_visit!(session, previous_shell_id)
    record_shell_csp!(session)
    if previous_shell_id.nil? || shell_info_for(session)[:shell_id] != previous_shell_id
      clear_soft_visit_unsafe!(session)
    end
  end

  def self.shell_info_for(session)
    @shell_info_by_session[session.object_id] || { csp: "", shell_id: nil, fingerprint: nil }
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

  def self.soft_enabled?
    enabled?
  end

  def self.ineligible_reason(
    session,
    example: RSpec.current_example,
    require_touched: false,
    require_sole_page: false
  )
    return "disabled" unless enabled?
    return "no_server" unless session.server
    return "server_error" if session.server.error

    if example
      return "reuse_page_false" unless SystemDrivers.reuse_page?(example)
      return "time_metadata" if example.metadata[:time]
      return "timezone_metadata" if example.metadata[:timezone]
    end

    sessions = Capybara.send(:session_pool).values
    touched_count = sessions.count { _1.instance_variable_get(:@touched) }
    if require_touched
      return "touched_sessions:#{touched_count}" if touched_count != 1
    elsif touched_count > 1
      return "touched_sessions:#{touched_count}"
    end

    driver = session.driver
    return "unsupported_driver" unless driver.respond_to?(:command)

    raw_page = driver.instance_variable_get(:@page)
    return "no_page" unless raw_page
    return "reuse_unsafe" if raw_page.reuse_unsafe
    return "page_clock" if raw_page.clock
    return "page_routes" if raw_page.routes
    return "context_mismatch" if raw_page.context_id != driver.instance_variable_get(:@context_id)

    origin = origin_for(session.server.base_url)
    return "origin_mismatch" if !origin
    return "origin_mismatch" if raw_page.reuse_origin && raw_page.reuse_origin != origin
    return "multiple_pages" if require_sole_page && !driver.send(:sole_browser_page?)

    nil
  end

  def self.try_soft_visit(session, visit_uri)
    return nil unless soft_enabled? && !parked?(session)
    return nil if soft_visit_unsafe?(session)
    return nil if visit_uri.to_s.include?("/become.json")

    full_url = resolve_same_origin_url(session, visit_uri)
    return nil unless full_url

    return nil if ineligible_reason(session)

    shell_info = shell_info_for(session)
    return nil unless shell_info[:shell_id]

    if shell_info[:fingerprint] && shell_info[:fingerprint] != runtime_fingerprint
      TestTelemetry.count(:warm_precheck_skips)
      return nil
    end

    session.server.wait_for_pending_requests
    return nil if session.server.error

    result =
      eval_async(
        session.driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.softVisit(#{full_url.to_json}, #{shell_info[:csp].to_json}, #{shell_info[:shell_id].to_json}) : { adopted: false, reason: 'no_runtime' }",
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

    shell_info = shell_info_for(session)
    if !shell_info[:shell_id] || soft_visit_unsafe?(session) || ineligible_reason(session)
      mark_unparked!(session)
      return nil
    end

    result =
      eval_async(
        session.driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.signIn(#{full_url.to_json}, #{shell_info[:shell_id].to_json}) : { ok: false, reason: 'no_runtime' }",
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
    shell_info = shell_info_for(session)
    if !full_url || !shell_info[:shell_id] || soft_visit_unsafe?(session) ||
         ineligible_reason(session)
      mark_unparked!(session)
      return nil
    end

    if shell_info[:fingerprint] && shell_info[:fingerprint] != runtime_fingerprint
      mark_unparked!(session)
      TestTelemetry.count(:warm_precheck_skips)
      return nil
    end

    result =
      eval_async(
        session.driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.warmVisit(#{full_url.to_json}, #{shell_info[:csp].to_json}, #{shell_info[:shell_id].to_json}) : { adopted: false, reason: 'no_runtime' }",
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
    return fallback(session, "execute_script_used") if soft_visit_unsafe?(session)

    if (
         reason =
           ineligible_reason(session, example:, require_touched: true, require_sole_page: true)
       )
      return fallback(session, reason)
    end

    shell_info = shell_info_for(session)
    return fallback(session, "missing_shell_id") unless shell_info[:shell_id]

    session.server.wait_for_pending_requests
    return fallback(session, "server_error") if session.server.error

    driver = session.driver
    origin = origin_for(session.server.base_url)
    result =
      eval_async(
        driver,
        "window.__discourseWarmRuntime ? window.__discourseWarmRuntime.teardown({ expectedShellId: #{shell_info[:shell_id].to_json}, expectedOrigin: #{origin.to_json} }) : { ok: false, reason: 'no_runtime' }",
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

    raw_page = driver.instance_variable_get(:@page)
    raw_page.callbacks.clear if raw_page.respond_to?(:callbacks)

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
    clear_soft_visit_unsafe!(session)
    BlockRequestsMiddleware.clear_warm_replay!
    TestTelemetry.value(:reused_ember, false)
    TestTelemetry.value(:warm_fallback_reason, reason)
    false
  end

  module CapybaraSessionVisitPatch
    def execute_script(script, *args)
      if WarmSystemRuntime.enabled? && !WarmSystemRuntime.in_safe_script?
        WarmSystemRuntime.mark_soft_visit_unsafe!(self)
      end
      super
    end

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

          previous_shell_id = WarmSystemRuntime.shell_info_for(self)[:shell_id]
          result = super(target)
          WarmSystemRuntime.finish_cold_visit!(self, previous_shell_id)
          return result
        end

        if WarmSystemRuntime.soft_enabled? && @touched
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
            previous_shell_id = WarmSystemRuntime.shell_info_for(self)[:shell_id]
            result = super(target)
            WarmSystemRuntime.finish_cold_visit!(self, previous_shell_id)
            return result
          end
        end

        previous_shell_id = WarmSystemRuntime.shell_info_for(self)[:shell_id]
        result = super(visit_uri)
        WarmSystemRuntime.finish_cold_visit!(self, previous_shell_id)
        return result
      end

      super
    end
  end
end

Capybara::Session.prepend(WarmSystemRuntime::CapybaraSessionVisitPatch)
