# frozen_string_literal: true

module Discourse
  module ForkQuiesce
    ALLOWED_THREAD_NAMES = ["Pitchfork::Timeout", "Timeout stdlib thread"].freeze
    DEFAULT_TIMEOUT = 0.2

    class LogsterSchedulerParticipant
      def quiesce_for_fork(timeout: DEFAULT_TIMEOUT)
        return true if !defined?(Logster::Scheduler)

        thread = Logster::Scheduler.thread
        return true if !thread&.alive?
        return false if !Logster::Scheduler.queue.empty?

        Logster::Scheduler.queue << :terminate
        !!thread.join(timeout)
      end

      def resume_after_fork(forked:)
        return if !forked || !defined?(Logster::Scheduler)

        Logster::Scheduler.instance_variable_set(:@mutex, Mutex.new)
        Logster::Scheduler.instance_variable_set(:@queue, Queue.new)
        Logster::Scheduler.instance_variable_set(:@thread, nil)
      end
    end
    private_constant :LogsterSchedulerParticipant

    class TimerThreadParticipant
      def initialize
        @stopped_timers = []
      end

      def quiesce_for_fork(timeout: DEFAULT_TIMEOUT)
        return true if !defined?(MessageBus::TimerThread)

        ObjectSpace.each_object(MessageBus::TimerThread) do |timer|
          thread = timer.instance_variable_get(:@thread)
          next if !thread&.alive?

          @stopped_timers << timer
          timer.stop
          return false if thread.alive?
        end

        true
      end

      def resume_after_fork(forked:)
        if forked
          @stopped_timers.each do |timer|
            timer.instance_variable_set(:@mutex, Mutex.new)
            timer.instance_variable_set(:@thread, nil)
          end
          MessageBus.instance_variable_set(:@timer_thread, nil) if defined?(MessageBus)
        else
          @stopped_timers.each do |timer|
            timer.instance_variable_set(:@stopped, false)
            timer.queue {}
          end
        end
      end
    end
    private_constant :TimerThreadParticipant

    @mutex = Mutex.new

    def self.with_quiesced_threads(
      timeout: DEFAULT_TIMEOUT,
      logger: Rails.logger,
      allowed_thread_names: ALLOWED_THREAD_NAMES
    )
      return false if !@mutex.try_lock

      parent_pid = Process.pid
      quiesced = []

      begin
        participants.each do |participant|
          if !participant.quiesce_for_fork(timeout:)
            logger&.info(
              "ForkQuiesce: skipped fork because #{participant_name(participant)} is busy",
            )
            return false
          end
          quiesced << participant
        end

        stray_threads = unexpected_threads(allowed_thread_names:)
        if stray_threads.any?
          log_unexpected_threads(stray_threads, logger:)
          return false
        end

        yield
        true
      ensure
        forked = Process.pid != parent_pid
        quiesced.reverse_each { |participant| participant.resume_after_fork(forked:) }

        if forked
          @mutex = Mutex.new
        else
          @mutex.unlock
        end
      end
    end

    def self.after_fork
      @mutex = Mutex.new
      participants.each { |participant| participant.resume_after_fork(forked: true) }
    end

    def self.unexpected_threads(allowed_thread_names: ALLOWED_THREAD_NAMES)
      Thread.list.select do |thread|
        thread != Thread.current && thread.alive? && !thread.thread_variable_get(:fork_safe) &&
          !allowed_thread_names.include?(thread.name)
      end
    end

    def self.participants
      list = []
      list << Scheduler::Defer if defined?(Scheduler::Defer)
      if defined?(Scheduler::ThreadPool)
        list.concat(ObjectSpace.each_object(Scheduler::ThreadPool).to_a)
      end
      list << CachedCounting if defined?(CachedCounting)

      if defined?(SignalTrapLogger)
        instance = SignalTrapLogger.instance_variable_get(:@singleton__instance__)
        list << instance if instance
      end

      list << FinalDestination::Resolver if defined?(FinalDestination::Resolver)
      list << LogsterSchedulerParticipant.new if defined?(Logster::Scheduler)
      list << TimerThreadParticipant.new if defined?(MessageBus::TimerThread)
      list
    end
    private_class_method :participants

    def self.participant_name(participant)
      participant.is_a?(Module) ? participant.name : participant.class.name
    end
    private_class_method :participant_name

    def self.log_unexpected_threads(threads, logger:)
      return if !logger

      details =
        threads.map do |thread|
          backtrace = (thread.backtrace || []).first(10).join("\n  ")
          "#{thread.name || thread.inspect} (status=#{thread.status}):\n  #{backtrace}"
        end

      logger.warn(
        "ForkQuiesce: aborted fork due to #{threads.size} unexpected thread(s):\n#{details.join("\n")}",
      )
    end
    private_class_method :log_unexpected_threads
  end
end
