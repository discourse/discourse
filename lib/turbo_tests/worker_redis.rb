# frozen_string_literal: true

require "fileutils"
require "socket"
require "tmpdir"

module TurboTests
  module WorkerRedis
    ROOT = Pathname.new(File.expand_path("../..", __dir__))
    private_constant :ROOT

    START_TIMEOUT_SECONDS = 5.0
    private_constant :START_TIMEOUT_SECONDS

    STOP_TIMEOUT_SECONDS = 2.0
    private_constant :STOP_TIMEOUT_SECONDS

    PROBE_READ_TIMEOUT_SECONDS = 0.2
    private_constant :PROBE_READ_TIMEOUT_SECONDS

    MAX_INFO_RESPONSE_BYTES = 64 * 1024
    private_constant :MAX_INFO_RESPONSE_BYTES

    class Instance
      attr_reader :pid, :port, :dir

      def initialize(pid:, port:, dir:)
        @pid = pid
        @port = port
        @dir = dir
        @stopped = false
      end

      def stop(grace_seconds: STOP_TIMEOUT_SECONDS)
        return if @stopped

        @stopped = true
        WorkerRedis.stop(@pid, grace_seconds:)
        FileUtils.rm_rf(@dir) if @dir
      end

      def mark_exited!
        @stopped = true
        FileUtils.rm_rf(@dir) if @dir
      end
    end

    class << self
      def start(n:, timeout: START_TIMEOUT_SECONDS)
        port = 10_000 + n
        base_dir = ROOT.join("tmp/test_data_#{n}")
        FileUtils.mkdir_p(base_dir)
        redis_dir = Dir.mktmpdir("redis-#{Process.pid}-", base_dir.to_s)

        pid =
          begin
            Process.spawn(
              { "LD_PRELOAD" => nil },
              "redis-server",
              "--dir",
              redis_dir,
              "--port",
              port.to_s,
              in: File::NULL,
              out: File::NULL,
              err: File::NULL,
            )
          rescue Exception
            FileUtils.rm_rf(redis_dir)
            raise
          end

        instance = Instance.new(pid:, port:, dir: redis_dir)
        owner_pid = Process.pid
        at_exit { instance.stop if Process.pid == owner_pid }

        begin
          wait_for_redis!(port:, pid:, timeout:, instance:)
        rescue Exception
          instance.stop
          raise
        end

        instance
      end

      def wait_for_redis!(port:, pid:, timeout: START_TIMEOUT_SECONDS, instance: nil)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
        loop do
          if Process.waitpid(pid, Process::WNOHANG)
            instance&.mark_exited!
            raise "redis-server on port #{port} exited before becoming ready"
          end

          case probe_redis_pid(port:, pid:, deadline:)
          when :ready
            return
          when :wrong_owner
            instance ? instance.stop : stop(pid)
            raise "Port #{port} is already in use by another process"
          end

          if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
            instance ? instance.stop : stop(pid)
            raise "Timed out waiting for redis-server on port #{port}"
          end

          sleep 0.005
        end
      end

      def stop(pid, grace_seconds: STOP_TIMEOUT_SECONDS)
        return unless pid

        Process.kill("SIGTERM", pid)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + grace_seconds
        loop do
          return if Process.waitpid(pid, Process::WNOHANG)
          break if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

          sleep 0.01
        end

        Process.kill("SIGKILL", pid)
        Process.waitpid(pid)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      end

      private

      def probe_redis_pid(port:, pid:, deadline:)
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        remaining = deadline - now
        return :retry if remaining <= 0

        connect_timeout = [remaining, PROBE_READ_TIMEOUT_SECONDS].min
        socket = Socket.tcp("127.0.0.1", port, connect_timeout:)
        socket.write("INFO server\r\n")

        read_deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + PROBE_READ_TIMEOUT_SECONDS
        probe_deadline = [deadline, read_deadline].min
        buffer = +""
        length = nil
        header_end = nil

        loop do
          return :wrong_owner if !buffer.empty? && !buffer.start_with?("$")

          if header_end.nil? && (crlf = buffer.index("\r\n"))
            header = buffer.byteslice(0, crlf)
            return :wrong_owner unless header.match?(/\A\$\d+\z/)

            length = header[1..].to_i
            return :wrong_owner if length > MAX_INFO_RESPONSE_BYTES

            header_end = crlf + 2
          end

          if header_end && buffer.bytesize >= header_end + length
            body = buffer.byteslice(header_end, length)
            return body.match?(/^process_id:#{pid}\r?$/) ? :ready : :wrong_owner
          end

          return :wrong_owner if buffer.bytesize >= MAX_INFO_RESPONSE_BYTES

          wait = probe_deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
          return :retry if wait <= 0 || !IO.select([socket], nil, nil, wait)

          max_read = [4096, MAX_INFO_RESPONSE_BYTES - buffer.bytesize].min
          chunk = socket.read_nonblock(max_read, exception: false)
          return :retry if chunk.nil?
          next if chunk == :wait_readable

          buffer << chunk
        end
      rescue IOError, SystemCallError
        :retry
      ensure
        socket&.close unless socket&.closed?
      end
    end
  end
end
