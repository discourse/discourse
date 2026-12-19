# frozen_string_literal: true

require "fileutils"
require "net/http"
require "socket"
require "tmpdir"

# Starts an edge proxy in front of the test Rails server so specs can
# exercise edge behavior against the real application. The same specs run
# against either implementation; EDGE selects it (default: nginx).
#
#   EDGE=hedgehog HEDGEHOG_BIN=../hedgehog/target/release/hedgehog \
#     bin/rspec spec/integration/edge_proxy_spec.rb
#
# Specs must not branch on which edge is under test; adapters expose the
# small shared surface (start/stop/url/get/access_log/dynamic_marker_header).
class EdgeTestProxy
  class << self
    def build(upstream_port:)
      selected_class.new(upstream_port: upstream_port)
    end

    def available?
      selected_class.available?
    end

    def selected_class
      case ENV.fetch("EDGE", "nginx")
      when "hedgehog"
        Hedgehog
      when "nginx"
        Nginx
      else
        raise "unknown EDGE #{ENV["EDGE"].inspect} (expected nginx or hedgehog)"
      end
    end
  end

  attr_reader :port, :tmpdir

  def initialize(upstream_port:)
    @upstream_port = upstream_port
  end

  def start
    raise NotImplementedError
  end

  def stop
    if @pid
      Process.kill("TERM", @pid)
      Process.wait(@pid)
    end
  rescue Errno::ECHILD, Errno::ESRCH
    nil
  ensure
    @pid = nil
    FileUtils.remove_entry(@tmpdir) if @tmpdir && File.exist?(@tmpdir)
    @tmpdir = nil
  end

  def url
    "http://127.0.0.1:#{port}"
  end

  def get(path)
    Net::HTTP.get_response(URI("#{url}#{path}"))
  end

  def access_log
    raise NotImplementedError
  end

  # Response header proving a dynamic request reached Rails. Each edge
  # marks this differently (nginx via a test outlet, hedgehog via the
  # app's own route header); specs only assert presence.
  def dynamic_marker_header
    raise NotImplementedError
  end

  protected

  def available_port
    TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
  end

  def wait_until_ready
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5

    loop do
      TCPSocket.new("127.0.0.1", port).close
      return
    rescue Errno::ECONNREFUSED, Errno::EADDRNOTAVAIL
      raise startup_error if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
      sleep 0.05
    end
  end

  def startup_error
    logs =
      %w[stderr.log stdout.log error.log access.log].filter_map do |filename|
        path = File.join(@tmpdir, filename)
        "--- #{filename} ---\n#{File.read(path)}" if File.exist?(path)
      end
    "#{self.class.name.split("::").last.downcase} did not start on port #{port}\n#{logs.join("\n")}"
  end

  class Nginx < EdgeTestProxy
    def self.available?
      executable.present?
    end

    def self.executable
      override = ENV["NGINX_BIN"]
      return override if override.present? && File.executable?(override)

      ENV
        .fetch("PATH", "")
        .split(File::PATH_SEPARATOR)
        .map { |path| File.join(path, "nginx") }
        .find { |path| File.file?(path) && File.executable?(path) }
    end

    def start
      @tmpdir = Dir.mktmpdir("nginx-spec-")
      @port = available_port
      FileUtils.mkdir_p(File.join(@tmpdir, "cache"))
      FileUtils.mkdir_p(File.join(@tmpdir, "outlets"))
      FileUtils.mkdir_p(File.join(@tmpdir, "outlets", "discourse"))
      File.write(
        File.join(@tmpdir, "outlets", "discourse", "test.conf"),
        "add_header X-Nginx-Discourse-Fallback true always;\n",
      )
      File.write(sample_config_path, test_config)
      File.write(wrapper_config_path, wrapper_config)

      @pid =
        Process.spawn(
          self.class.executable,
          "-c",
          wrapper_config_path,
          "-p",
          @tmpdir,
          "-e",
          File.join(@tmpdir, "startup-error.log"),
          out: File.join(@tmpdir, "stdout.log"),
          err: File.join(@tmpdir, "stderr.log"),
        )

      wait_until_ready
      self
    rescue StandardError
      stop
      raise
    end

    def access_log
      path = File.join(@tmpdir, "access.log")
      File.exist?(path) ? File.read(path) : ""
    end

    def dynamic_marker_header
      "X-Nginx-Discourse-Fallback"
    end

    private

    def test_config
      File
        .read(Rails.root.join("config/nginx.sample.conf"))
        .gsub("server 127.0.0.1:3000;", "server 127.0.0.1:#{@upstream_port};")
        .gsub("listen 80;", "listen 127.0.0.1:#{port};")
        .gsub("/var/nginx/cache", File.join(@tmpdir, "cache"))
        .gsub("/var/log/nginx/access.log", File.join(@tmpdir, "access.log"))
        .gsub("/var/log/nginx/error.log", File.join(@tmpdir, "error.log"))
        .gsub("/var/www/discourse/public", Rails.root.join("frontend/discourse/dist").to_s)
        .gsub("conf.d/outlets/", File.join(@tmpdir, "outlets/"))
        .lines
        .map { |line| line.match?(/^\s*brotli/) ? "# #{line}" : line }
        .join
    end

    def wrapper_config
      <<~NGINX
        worker_processes 1;
        daemon off;
        error_log #{File.join(@tmpdir, "error.log")} warn;
        pid #{File.join(@tmpdir, "nginx.pid")};

        events {
          worker_connections 256;
        }

        http {
          include #{mime_types_path};
          default_type application/octet-stream;
          client_body_temp_path #{File.join(@tmpdir, "client_body_temp")};
          proxy_temp_path #{File.join(@tmpdir, "proxy_temp")};
          fastcgi_temp_path #{File.join(@tmpdir, "fastcgi_temp")};
          uwsgi_temp_path #{File.join(@tmpdir, "uwsgi_temp")};
          scgi_temp_path #{File.join(@tmpdir, "scgi_temp")};
          include #{sample_config_path};
        }
      NGINX
    end

    def mime_types_path
      executable = self.class.executable
      candidates = [
        ENV["NGINX_MIME_TYPES"],
        executable && File.expand_path("../conf/mime.types", File.dirname(executable)),
        "/etc/nginx/mime.types",
      ]

      candidates.compact.find { |path| File.file?(path) } || raise("nginx mime.types not found")
    end

    def sample_config_path
      File.join(@tmpdir, "discourse.conf")
    end

    def wrapper_config_path
      File.join(@tmpdir, "nginx.conf")
    end
  end

  class Hedgehog < EdgeTestProxy
    def self.available?
      binary.present? && File.executable?(binary)
    end

    def self.binary
      ENV["HEDGEHOG_BIN"]
    end

    def start
      @tmpdir = Dir.mktmpdir("hedgehog-spec-")
      @port = available_port

      @pid =
        Process.spawn(
          {
            "LISTEN_ADDR" => "127.0.0.1:#{@port}",
            "DISCOURSE_UPSTREAM" => "127.0.0.1:#{@upstream_port}",
            "PUBLIC_ROOT" => Rails.root.join("frontend/discourse/dist").to_s,
            "SHUTDOWN_GRACE_SECS" => "0",
          },
          self.class.binary,
          out: access_log_path,
          err: File.join(@tmpdir, "stderr.log"),
        )

      wait_until_ready
      self
    rescue StandardError
      stop
      raise
    end

    def access_log
      File.exist?(access_log_path) ? File.read(access_log_path) : ""
    end

    def dynamic_marker_header
      "X-Discourse-Route"
    end

    # Capped shutdown: TERM, wait briefly for the graceful drain, then
    # escalate so a wedged proxy can never hang the suite.
    def stop
      if @pid
        begin
          Process.kill("TERM", @pid)
          40.times do
            break unless alive?
            sleep 0.25
          end
          Process.kill("KILL", @pid) if alive?
          Process.wait(@pid)
        rescue Errno::ECHILD, Errno::ESRCH
          nil
        end
      end
    ensure
      @pid = nil
      FileUtils.remove_entry(@tmpdir) if @tmpdir && File.exist?(@tmpdir)
      @tmpdir = nil
    end

    private

    def alive?
      Process.kill(0, @pid)
      true
    rescue Errno::ESRCH
      false
    end

    def access_log_path
      File.join(@tmpdir, "access.log")
    end
  end
end
