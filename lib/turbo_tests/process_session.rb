# frozen_string_literal: true

module TurboTests
  class ProcessSession
    def self.stop_all(sessions)
      active = sessions.reject(&:stopped?)
      return true if active.empty?

      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
      active.each { |session| session.signal("TERM") }
      groups = groups_for(active)
      groups.each { |group| signal(signal: "TERM", pid: -group) }

      while groups.any? || active.any?(&:running?)
        break if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

        sleep 0.05
        groups = groups_for(active)
      end

      if groups.any? || active.any?(&:running?)
        active.each { |session| session.signal("KILL") }
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1
        loop do
          groups = groups_for(active)
          break if groups.empty? && active.none?(&:running?)
          return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

          groups.each { |group| signal(signal: "KILL", pid: -group) }
          sleep 0.05
        end
      end

      active.each { |session| session.instance_variable_set(:@stopped, true) }
      true
    end

    def self.groups_for(sessions)
      session_ids = sessions.map(&:pid).to_set
      IO
        .popen(%w[ps -axo pid=,stat=], &:read)
        .lines
        .filter_map do |line|
          pid, status = line.split
          next if !status || status.start_with?("Z")

          pid = pid.to_i
          Process.getpgid(pid) if session_ids.include?(Process.getsid(pid))
        rescue Errno::ESRCH, Errno::EPERM
          nil
        end
        .uniq
    end

    def self.signal(signal:, pid:)
      Process.kill(signal, pid)
    rescue Errno::ESRCH
      nil
    end

    private_class_method :groups_for, :signal

    attr_reader :pid

    def initialize(command:, env:, redirects: {})
      # Only the command should load Bundler and any helpers in RUBYOPT.
      @pid =
        Process.spawn(
          env,
          RbConfig.ruby,
          "--disable=gems,rubyopt",
          "-e",
          "Process.setsid; exec(*ARGV)",
          "--",
          *command,
          in: File::NULL,
          **redirects,
        )
      @waiter = Process.detach(@pid)
      @stopped = false
    end

    def status
      @waiter.value
    end

    def running?
      @waiter.alive?
    end

    def stopped?
      @stopped
    end

    def stop
      self.class.stop_all([self])
    end

    def signal(signal)
      Process.kill(signal, @pid) if running?
    rescue Errno::ESRCH
      nil
    end
  end

  class ForkedProcessSession
    Status =
      Struct.new(:pid, :exitstatus, :termsig, keyword_init: true) do
        def success?
          exitstatus == 0 && termsig.nil?
        end

        def signaled?
          !termsig.nil?
        end

        def to_s
          if termsig
            "pid #{pid} SIG#{Signal.signame(termsig)} (signal #{termsig})"
          else
            "pid #{pid} exit #{exitstatus}"
          end
        end
      end

    attr_accessor :pid

    def initialize(pid: nil)
      @pid = pid
      @status_queue = Queue.new
      @exited = false
      @stopped = false
    end

    def complete(exitstatus:, termsig:)
      return if @exited

      @exited = true
      @status_queue << Status.new(pid: @pid, exitstatus:, termsig:)
    end

    def status
      @status ||= @status_queue.pop
    end

    def running?
      !@exited
    end

    def stopped?
      @stopped
    end

    def stop
      ProcessSession.stop_all([self])
    end

    def signal(signal)
      Process.kill(signal, @pid) if @pid && running?
    rescue Errno::ESRCH
      nil
    end
  end
end
