# frozen_string_literal: true

require "landlock"
require "msgpack"
require "rbconfig"

module Discourse
  class SafeExec
    Error = Class.new(StandardError)
    TimeoutError = Class.new(Error)
    OutputTooLargeError = Class.new(Error)
    ExecutionError = Class.new(Error)

    DEFAULT_READ_PATHS = %w[/bin /lib /lib64 /usr].freeze
    DEFAULT_EXECUTE_PATHS = %w[/bin /lib /lib64 /usr].freeze
    DYNAMIC_LINKER_CACHE_PATH = "/etc/ld.so.cache"
    DEFAULT_FORK_OPEN_FILES = 64
    private_constant :DYNAMIC_LINKER_CACHE_PATH, :DEFAULT_FORK_OPEN_FILES

    def self.capture(
      *command,
      read: [],
      write: [],
      execute: [],
      timeout: nil,
      failure_message: "",
      success_status_codes: [0],
      env: nil,
      unsetenv_others: false,
      chdir: nil,
      connect_tcp: nil,
      bind_tcp: nil,
      rlimits: {},
      seccomp_deny_network: false,
      seccomp_deny_child_processes: false,
      max_output_bytes: nil,
      truncate_output: false
    )
      if ::Landlock.supported?
        result =
          ::Landlock.capture(
            command,
            read: read,
            write: write,
            execute: execute,
            timeout: timeout,
            failure_message: failure_message,
            success_status_codes: success_status_codes,
            env: env,
            unsetenv_others: unsetenv_others,
            chdir: chdir,
            connect_tcp: connect_tcp,
            bind_tcp: bind_tcp,
            rlimits: rlimits,
            seccomp_deny_network: seccomp_deny_network,
            seccomp_deny_child_processes: seccomp_deny_child_processes,
            max_output_bytes: max_output_bytes,
            truncate_output: truncate_output,
          )

        return result.stdout if result.output_truncated? && truncate_output

        if !result.status.exited? || !success_status_codes.include?(result.status.exitstatus)
          raise_command_error(command, failure_message, result)
        end

        result.stdout
      else
        fallback_command = env ? [env, *command] : command
        Discourse::Utils.execute_command(
          *fallback_command,
          timeout: timeout,
          failure_message: failure_message,
          success_status_codes: success_status_codes,
          chdir: chdir || ".",
          unsetenv_others: unsetenv_others,
        )
      end
    rescue ::Landlock::CommandError => e
      raise Discourse::Utils::CommandError.new(
              e.message,
              stdout: e.stdout,
              stderr: e.stderr,
              status: e.status,
            )
    end

    def self.fork(
      read: [],
      write: [],
      timeout: 10,
      cpu_seconds: 10,
      memory_headroom_bytes: 256 * 1024 * 1024,
      file_size_bytes: 0,
      open_files: DEFAULT_FORK_OPEN_FILES,
      max_output_bytes: 5 * 1024 * 1024,
      &block
    )
      raise ArgumentError, "fork requires a block" if !block

      sandbox_supported = landlock_supported?
      read_paths =
        existing_paths(
          [
            *DEFAULT_READ_PATHS,
            DYNAMIC_LINKER_CACHE_PATH,
            RbConfig::CONFIG["rubylibprefix"],
            RbConfig::CONFIG["rubyarchdir"],
            *read,
          ],
        )
      write_paths = existing_paths(write)
      rlimits =
        build_fork_rlimits(cpu_seconds:, memory_headroom_bytes:, file_size_bytes:, open_files:)

      result =
        ::Landlock.fork(
          read: read_paths,
          write: write_paths,
          execute: [],
          timeout: Float(timeout),
          rlimits:,
          seccomp_deny_network: sandbox_supported,
          seccomp_deny_child_processes: sandbox_supported,
          max_output_bytes:,
          unsetenv_others: true,
          on_unsupported: :run_without_landlock,
        ) do |stdout, _stderr|
          stdout.binmode
          payload =
            begin
              { "status" => "ok", "value" => yield }
            rescue StandardError => e
              {
                "status" => "error",
                "class" => e.class.name,
                "message" =>
                  e.message.to_s.dup.force_encoding(Encoding::UTF_8).byteslice(0, 4096).scrub,
              }
            end
          stdout.write(MessagePack.pack(payload))
        rescue SignalException => e
          exit!(128 + e.signo)
        end

      raise TimeoutError, "Sandboxed execution timed out" if result.timed_out?
      raise ExecutionError, fork_failure_message(result) if !result.success?
      raise ExecutionError, "Invalid sandbox response" if result.stdout.empty?

      response = MessagePack.unpack(result.stdout)
      if response.is_a?(Hash) && response["status"] == "ok"
        response["value"]
      elsif response.is_a?(Hash) && response["status"] == "error"
        raise ExecutionError, "#{response["class"]}: #{response["message"]}"
      else
        raise ExecutionError, "Invalid sandbox response"
      end
    rescue ::Landlock::CommandError => e
      if e.message.include?("output exceeded")
        raise OutputTooLargeError, e.message
      else
        raise ExecutionError, e.message
      end
    rescue MessagePack::UnpackError, EOFError
      raise ExecutionError, "Invalid sandbox response"
    end

    def self.landlock_supported?
      ::Landlock.supported?
    end

    def self.default_read_paths
      existing_paths(DEFAULT_READ_PATHS)
    end

    def self.default_execute_paths
      existing_paths(DEFAULT_EXECUTE_PATHS)
    end

    def self.existing_paths(paths)
      Array(paths).filter { |path| path.to_s != "" && File.exist?(path) }.uniq
    end

    def self.build_fork_rlimits(cpu_seconds:, memory_headroom_bytes:, file_size_bytes:, open_files:)
      limits = { cpu_seconds:, file_size_bytes:, open_files: }.compact
      if memory_headroom_bytes && (vm_size = current_vm_size_bytes)
        limits[:memory_bytes] = vm_size + memory_headroom_bytes
      end
      limits
    end
    private_class_method :build_fork_rlimits

    def self.current_vm_size_bytes
      return nil if RUBY_PLATFORM.include?("darwin") || !File.readable?("/proc/self/status")

      vm_kb = File.read("/proc/self/status")[/^VmSize:\s+(\d+)\s+kB$/, 1]
      vm_kb ? vm_kb.to_i * 1024 : nil
    end
    private_class_method :current_vm_size_bytes

    def self.fork_failure_message(result)
      stderr = result.stderr.to_s.dup.force_encoding(Encoding::UTF_8).scrub.strip
      message =
        stderr.empty? ? "Sandboxed execution failed" : "Sandboxed execution failed: #{stderr}"
      message.byteslice(0, 4096).scrub
    end
    private_class_method :fork_failure_message

    def self.raise_command_error(command, failure_message, result)
      message =
        [command.join(" "), failure_message, result.stderr].filter { |part| part.to_s != "" }
          .join("\n")
      raise Discourse::Utils::CommandError.new(
              message,
              stdout: result.stdout,
              stderr: result.stderr,
              status: result.status,
            )
    end
    private_class_method :raise_command_error
  end
end
