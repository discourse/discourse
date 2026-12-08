# frozen_string_literal: true

# This class is used to log messages to a specified logger from within a `Signal.trap` context. Most loggers rely on
# methods that are prohibited within a `Signal.trap` context, so this class is used to queue up log messages and then
# log them from a separate thread outside of the `Signal.trap` context.
#
# Example:
#   Signal.trap("USR1") do
#     SignalTrapLogger.instance.log(Rails.logger, "Received USR1 signal")
#   end
#
# Do note that you need to call `SignalTrapLogger.instance.after_fork` after forking a new process to ensure that the
# logging thread is running in the new process.
class SignalTrapLogger
  include Singleton

  def initialize
    @queue = Queue.new
    @mutex = Mutex.new
    @paused = false
    ensure_logging_thread_running
  end

  def log(logger, message, level: :info)
    @queue << { logger:, message:, level: }
  end

  def after_fork
    ensure_logging_thread_running
  end

  def quiesce_for_fork(timeout: 0.2)
    thread =
      @mutex.synchronize do
        return false if !@queue.empty?

        @paused = true
        current_thread = @thread
        @thread = nil
        current_thread
      end

    if thread&.alive?
      @queue << :stop
      if !thread.join(timeout)
        @mutex.synchronize do
          @thread = thread if thread.alive?
          @paused = false
        end
        return false
      end
    end

    true
  end

  def resume_after_fork(forked:)
    if forked
      @mutex = Mutex.new
      @queue = Queue.new
      @thread = nil
      @paused = false
    else
      @mutex.synchronize do
        @paused = false
        ensure_logging_thread_running_locked
      end
    end
  end

  private

  def ensure_logging_thread_running
    @mutex.synchronize { ensure_logging_thread_running_locked }
  end

  def ensure_logging_thread_running_locked
    return if @paused || @thread&.alive?

    @thread =
      Thread.new do
        Thread.current.name = "signal_trap_logger"
        loop do
          log_entry = @queue.pop
          break if log_entry == :stop

          log_entry[:logger].public_send(log_entry[:level], log_entry[:message])
        rescue => error
          Rails.logger.error(
            "Error in SignalTrapLogger thread: #{error.message}\n#{error.backtrace.join("\n")}",
          )
        end
      end
  end
end
