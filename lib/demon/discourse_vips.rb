# frozen_string_literal: true

require "demon/base"
require "discourse_vips"

class Demon::DiscourseVips < Demon::Base
  attr_reader :socket_path

  def self.prefix
    "discourse_vips"
  end

  def self.start(verbose: false, logger: nil, socket_path: nil)
    resolved_socket_path = socket_path || ::DiscourseVips::WorkerProcess.shared_socket_path
    ::DiscourseVips::Client.use_shared_worker(socket_path: resolved_socket_path)
    @demons ||= {}
    demon = @demons["#{prefix}_0"]
    if !demon || demon.socket_path != resolved_socket_path
      demon&.stop
      demon = @demons["#{prefix}_0"] = new(0, verbose:, logger:, socket_path: resolved_socket_path)
    end
    demon.start
    ::DiscourseVips.version
  rescue StandardError
    stop
    raise
  end

  def self.release_inherited_worker
    demons&.each_value(&:release_inherited_worker)
  end

  def initialize(
    index,
    rails_root: nil,
    parent_pid: nil,
    verbose: false,
    logger: nil,
    socket_path: nil
  )
    super(index, rails_root:, parent_pid:, verbose:, logger:)
    @socket_path = socket_path || ::DiscourseVips::WorkerProcess.shared_socket_path
  end

  def start
    return if @pid || @started

    @started = true
    run
  end

  def run
    @worker_process&.discard
    @worker_process = ::DiscourseVips::WorkerProcess.new(socket_path: @socket_path)
    @pid = @worker_process.pid
  rescue StandardError
    @worker_process&.shutdown
    @worker_process = nil
    @pid = nil
    @started = false
    raise
  end

  def stop
    @started = false
    @worker_process&.shutdown
  ensure
    @worker_process = nil
    @pid = nil
  end

  def release_inherited_worker
    @worker_process&.discard
    @worker_process = nil
  end
end
