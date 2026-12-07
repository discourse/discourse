# frozen_string_literal: true

# Captures browser console messages and page errors during system specs
# and dumps them into the failure output.
class SystemBrowserLogger
  def self.for_example(page)
    return new(page) unless page.respond_to?(:system_spec_landing_url) && page.system_spec_landing_url

    logger = page.system_spec_logger ||= new(page, reusable: true)
    logger.logs.clear
    logger
  end

  def initialize(page, reusable: false)
    @page = page
    @logs = []
    listener_options = reusable ? { system_spec_internal: true } : {}

    page.on(
      "console",
      ->(msg) do
        @logs << {
          level: msg.type == "warning" ? "warn" : msg.type,
          message: msg.text,
          timestamp: Time.now.to_i * 1000,
          source: "console-api",
        }
      end,
      **listener_options,
    )

    page.on(
      "pageerror",
      ->(error) do
        @logs << {
          level: "error",
          message: error.message,
          stack: error.stack,
          timestamp: Time.now.to_i * 1000,
          source: "pageerror-api",
        }
      end,
      **listener_options,
    )
  end

  def logs
    @page.drain_browser_logs if @page.respond_to?(:drain_browser_logs)
    @logs
  end

  # Appends the captured console/page-error messages to a failure-output buffer,
  # skipping image/favicon load noise that's expected in system specs.
  def append_failure_logs(lines, logs: self.logs)
    lines << "~~~~~~~ JS LOGS ~~~~~~~"

    if logs.empty?
      lines << "(no logs)"
    else
      messages =
        logs.filter_map do |log|
          if (
               log[:message].include?("Failed to load resource: net::ERR_CONNECTION_REFUSED") &&
                 (log[:message].include?("uploads") || log[:message].include?("images"))
             ) || log[:message].include?("favicon.ico") ||
               # Machine-readable stacks for the deprecation report, not for humans.
               log[:message].start_with?("deprecation_detail:")
            next
          end

          log[:stack].presence || log[:message]
        end

      BrowserErrorStack.resolve(messages).each { |message| lines << message }
    end

    lines << "~~~~~ END JS LOGS ~~~~~"
  end
end
