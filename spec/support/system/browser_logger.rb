# frozen_string_literal: true

# Captures browser console messages and page errors during system specs
# and dumps them into the failure output.
class SystemBrowserLogger
  attr_reader :logs

  def self.attach(page)
    logger = page.instance_variable_get(:@_discourse_browser_logger)
    if logger
      logger.reset!
      logger.ensure_attached!(page)
      return logger
    end

    logger = new(page)
    page.instance_variable_set(:@_discourse_browser_logger, logger)
    logger
  end

  def initialize(page)
    @logs = []
    @console_handler = ->(msg) do
      @logs << {
        level: msg.type == "warning" ? "warn" : msg.type,
        message: msg.text,
        timestamp: Time.now.to_i * 1000,
        source: "console-api",
      }
    end
    @pageerror_handler = ->(error) do
      @logs << {
        level: "error",
        message: error.message,
        stack: error.stack,
        timestamp: Time.now.to_i * 1000,
        source: "pageerror-api",
      }
    end

    ensure_attached!(page)
  end

  def reset!
    @logs.clear
  end

  def ensure_attached!(page)
    raw_page = page.instance_variable_get(:@page)
    callbacks = raw_page.respond_to?(:callbacks) ? raw_page.callbacks : nil
    already_attached =
      raw_page && raw_page.equal?(@attached_raw_page) && callbacks &&
        callbacks["console"]&.include?(@console_handler)

    return if already_attached

    page.on("console", @console_handler)
    page.on("pageerror", @pageerror_handler)
    @attached_raw_page = raw_page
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
