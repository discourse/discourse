# frozen_string_literal: true

require "discourse/safe_exec"

RSpec.describe Discourse::SafeExec do
  describe ".capture" do
    it "delegates filesystem and seccomp sandboxing without Landlock network rules" do
      status = instance_double(Process::Status, exited?: true, exitstatus: 0)
      result =
        instance_double(
          Landlock::CaptureResult,
          stdout: "hello\n",
          stderr: "",
          status: status,
          output_truncated?: false,
        )

      allow(Landlock).to receive(:supported?).and_return(true)
      allow(Landlock).to receive(:capture).and_return(result)

      expect(
        described_class.capture(
          "echo",
          "hello",
          read: ["/tmp/input"],
          execute: described_class.default_execute_paths,
          timeout: 1,
          env: {
            "PATH" => ENV["PATH"].to_s,
          },
          unsetenv_others: true,
          rlimits: {
            cpu_seconds: 1,
          },
          seccomp_deny_network: true,
          seccomp_deny_child_processes: true,
          max_output_bytes: 1024,
          truncate_output: true,
        ),
      ).to eq("hello\n")

      expect(Landlock).to have_received(:capture).with(
        %w[echo hello],
        read: ["/tmp/input"],
        write: [],
        execute: described_class.default_execute_paths,
        timeout: 1,
        failure_message: "",
        success_status_codes: [0],
        env: {
          "PATH" => ENV["PATH"].to_s,
        },
        unsetenv_others: true,
        chdir: nil,
        connect_tcp: nil,
        bind_tcp: nil,
        rlimits: {
          cpu_seconds: 1,
        },
        seccomp_deny_network: true,
        seccomp_deny_child_processes: true,
        max_output_bytes: 1024,
        truncate_output: true,
      )
    end

    it "converts Landlock command failures to Discourse command errors" do
      status = instance_double(Process::Status, exited?: true, exitstatus: 1)
      result =
        instance_double(
          Landlock::CaptureResult,
          stdout: "",
          stderr: "nope",
          status: status,
          output_truncated?: false,
        )

      allow(Landlock).to receive(:supported?).and_return(true)
      allow(Landlock).to receive(:capture).and_return(result)

      expect { described_class.capture("false", failure_message: "failed") }.to raise_error(
        Discourse::Utils::CommandError,
        /failed\nnope/,
      )
    end

    it "converts Landlock::CommandError into a Discourse command error" do
      status = instance_double(Process::Status)

      allow(Landlock).to receive(:supported?).and_return(true)
      allow(Landlock).to receive(:capture).and_raise(
        Landlock::CommandError.new("boom", stdout: "out", stderr: "err", status: status),
      )

      expect { described_class.capture("tool") }.to raise_error(
        Discourse::Utils::CommandError,
        /boom/,
      )
    end

    it "returns truncated stdout without checking the terminated status" do
      status = instance_double(Process::Status, exited?: false, exitstatus: nil)
      result =
        instance_double(
          Landlock::CaptureResult,
          stdout: "x" * 1024,
          stderr: "",
          status: status,
          output_truncated?: true,
        )

      allow(Landlock).to receive(:supported?).and_return(true)
      allow(Landlock).to receive(:capture).and_return(result)

      expect(described_class.capture("tool", truncate_output: true)).to eq("x" * 1024)
    end

    it "runs unsandboxed when Landlock is unavailable on the system" do
      allow(Landlock).to receive(:supported?).and_return(false)
      allow(Discourse::Utils).to receive(:execute_command).and_return("hello\n")

      expect(described_class.capture("echo", "hello", chdir: "/tmp")).to eq("hello\n")

      expect(Discourse::Utils).to have_received(:execute_command).with(
        "echo",
        "hello",
        timeout: nil,
        failure_message: "",
        success_status_codes: [0],
        chdir: "/tmp",
        unsetenv_others: false,
      )
    end

    it "still strips the child environment in the unsandboxed fallback" do
      allow(Landlock).to receive(:supported?).and_return(false)

      previous_secret = ENV["SAFE_EXEC_SECRET"]
      ENV["SAFE_EXEC_SECRET"] = "hidden"
      output =
        described_class.capture(
          "sh",
          "-c",
          "printf '%s' \"${SAFE_EXEC_SECRET-unset}\"",
          env: {
            "PATH" => ENV["PATH"].to_s,
          },
          unsetenv_others: true,
        )

      expect(output).to eq("unset")
    ensure
      if previous_secret.nil?
        ENV.delete("SAFE_EXEC_SECRET")
      else
        ENV["SAFE_EXEC_SECRET"] = previous_secret
      end
    end

    it "captures stdout from a landlocked subprocess" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      output =
        described_class.capture(
          "echo",
          "hello",
          read: described_class.default_read_paths,
          execute: described_class.default_execute_paths,
        )

      expect(output).to eq("hello\n")
    end

    it "denies access to paths outside of the Landlock policy" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      Tempfile.create("safe-exec") do |tempfile|
        tempfile.write("secret")
        tempfile.close

        expect {
          described_class.capture(
            "cat",
            tempfile.path,
            read: described_class.default_read_paths,
            execute: described_class.default_execute_paths,
          )
        }.to raise_error(Discourse::Utils::CommandError)
      end
    end

    it "can clear the child environment" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      previous_secret = ENV["SAFE_EXEC_SECRET"]
      ENV["SAFE_EXEC_SECRET"] = "hidden"
      output =
        described_class.capture(
          "sh",
          "-c",
          "printf '%s' \"${SAFE_EXEC_SECRET-unset}\"",
          read: described_class.default_read_paths,
          execute: described_class.default_execute_paths,
          env: {
            "PATH" => ENV["PATH"].to_s,
          },
          unsetenv_others: true,
        )

      expect(output).to eq("unset")
    ensure
      if previous_secret.nil?
        ENV.delete("SAFE_EXEC_SECRET")
      else
        ENV["SAFE_EXEC_SECRET"] = previous_secret
      end
    end

    it "allows network access by default" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      script = <<~RUBY
        server = TCPServer.new("127.0.0.1", 0)
        TCPSocket.new("127.0.0.1", server.addr[1]).close
        server.close
      RUBY

      expect(
        described_class.capture(
          RbConfig.ruby,
          "--disable-gems",
          "-rsocket",
          "-e",
          script,
          read: described_class.default_read_paths,
          execute: described_class.default_execute_paths,
          env: {
            "PATH" => ENV["PATH"].to_s,
          },
          unsetenv_others: true,
        ),
      ).to eq("")
    end

    it "denies network syscalls when requested" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      expect {
        described_class.capture(
          RbConfig.ruby,
          "-rsocket",
          "-e",
          "UDPSocket.new",
          read: described_class.default_read_paths,
          execute: described_class.default_execute_paths,
          env: {
            "PATH" => ENV["PATH"].to_s,
          },
          unsetenv_others: true,
          seccomp_deny_network: true,
        )
      }.to raise_error(Discourse::Utils::CommandError)
    end

    it "denies child processes when requested" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      command = [RbConfig.ruby, "--disable-gems", "-e", "Process.wait(Process.spawn('/bin/true'))"]
      paths = described_class.default_read_paths
      execute_paths = described_class.default_execute_paths
      env = { "PATH" => ENV["PATH"].to_s }

      expect(
        described_class.capture(
          *command,
          read: paths,
          execute: execute_paths,
          env: env,
          unsetenv_others: true,
        ),
      ).to eq("")
      expect {
        described_class.capture(
          *command,
          read: paths,
          execute: execute_paths,
          env: env,
          unsetenv_others: true,
          seccomp_deny_child_processes: true,
        )
      }.to raise_error(Discourse::Utils::CommandError)
    end

    it "terminates commands that exceed the output limit" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      expect {
        described_class.capture(
          RbConfig.ruby,
          "-e",
          "STDOUT.write('x' * 2048)",
          read: described_class.default_read_paths,
          execute: described_class.default_execute_paths,
          env: {
            "PATH" => ENV["PATH"].to_s,
          },
          unsetenv_others: true,
          max_output_bytes: 1024,
        )
      }.to raise_error(Discourse::Utils::CommandError, /output exceeded 1024 bytes/)
    end

    it "truncates commands that exceed the output limit when requested" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      output =
        described_class.capture(
          RbConfig.ruby,
          "-e",
          "STDOUT.write('x' * 2048)",
          read: described_class.default_read_paths,
          execute: described_class.default_execute_paths,
          env: {
            "PATH" => ENV["PATH"].to_s,
          },
          unsetenv_others: true,
          max_output_bytes: 1024,
          truncate_output: true,
        )

      expect(output.bytesize).to eq(1024)
      expect(output).to eq("x" * 1024)
    end
  end

  describe ".fork" do
    it "returns the serialized result of a block executed in a sandboxed child" do
      result = described_class.fork(timeout: 5) { { "ok" => true, "pages" => %w[a b] } }

      expect(result).to eq({ "ok" => true, "pages" => %w[a b] })
    end

    it "propagates StandardError raised inside the block as ExecutionError" do
      expect {
        described_class.fork(timeout: 5) { raise ArgumentError, "bad input" }
      }.to raise_error(described_class::ExecutionError, /ArgumentError: bad input/)
    end

    it "scrubs truncated multibyte error messages from the child" do
      expect {
        described_class.fork(timeout: 5) { raise ArgumentError, "é" * 3000 }
      }.to raise_error(described_class::ExecutionError) { |error|
        expect(error.message.valid_encoding?).to eq(true)
      }
    end

    it "raises ExecutionError when the child exits cleanly without writing a response" do
      expect { described_class.fork(timeout: 5) { exit!(0) } }.to raise_error(
        described_class::ExecutionError,
        /Invalid sandbox response/,
      )
    end

    it "raises ExecutionError when the child writes a non-Hash payload to stdout" do
      expect {
        described_class.fork(timeout: 5) do
          $stdout.write("W")
          $stdout.flush
          exit!(0)
        end
      }.to raise_error(described_class::ExecutionError, /Invalid sandbox response/)
    end

    it "raises TimeoutError when the block exceeds the wall-clock timeout" do
      expect { described_class.fork(timeout: 0.2, cpu_seconds: 5) { sleep 5 } }.to raise_error(
        described_class::TimeoutError,
      )
    end

    it "does not run parent at_exit hooks when a forked child times out" do
      Tempfile.create("safe-exec-at-exit") do |marker|
        marker_path = marker.path
        File.delete(marker_path)
        parent_pid = Process.pid

        at_exit { File.write(marker_path, "ran") if Process.pid != parent_pid }

        expect {
          described_class.fork(
            write: [File.dirname(marker_path)],
            file_size_bytes: 1024,
            timeout: 0.2,
            cpu_seconds: 5,
          ) { sleep 5 }
        }.to raise_error(described_class::TimeoutError)
        expect(File.exist?(marker_path)).to eq(false)
      end
    end

    it "raises OutputTooLargeError when serialized output exceeds max_output_bytes" do
      expect {
        described_class.fork(timeout: 5, max_output_bytes: 1024) { "x" * 4096 }
      }.to raise_error(described_class::OutputTooLargeError)
    end

    it "enforces memory_headroom_bytes on Linux" do
      skip "Linux /proc/self/status is required" if !File.readable?("/proc/self/status")

      expect {
        described_class.fork(timeout: 5, memory_headroom_bytes: 128 * 1024 * 1024) do
          chunks = []
          loop { chunks << ("x" * (32 * 1024 * 1024)) }
        end
      }.to raise_error(described_class::ExecutionError)
    end

    it "denies reading files outside the Landlock allowlist" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      Tempfile.create("safe-exec-fork") do |tempfile|
        tempfile.write("secret")
        tempfile.close

        expect { described_class.fork(timeout: 5) { File.read(tempfile.path) } }.to raise_error(
          described_class::ExecutionError,
          /Errno::EACCES/,
        )

        expect(
          described_class.fork(read: [tempfile.path], timeout: 5) { File.read(tempfile.path) },
        ).to eq("secret")
      end
    end

    it "denies network access and child processes when Landlock is supported" do
      skip "Landlock is not supported" if !described_class.landlock_supported?

      expect { described_class.fork(timeout: 5) { UDPSocket.new } }.to raise_error(
        described_class::ExecutionError,
      )

      expect {
        described_class.fork(timeout: 5) { Process.wait(Process.spawn("/bin/true")) }
      }.to raise_error(described_class::ExecutionError)
    end
  end
end
