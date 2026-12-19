# frozen_string_literal: true

require "demon/discourse_vips"

RSpec.describe Demon::DiscourseVips do
  around do |example|
    shared_worker = DiscourseVips::Client.shared_worker?
    Dir.mktmpdir do |directory|
      @rails_root = Pathname.new(directory)
      example.run
    end
  ensure
    described_class.stop
    described_class.reset_demons
    if shared_worker
      DiscourseVips::Client.use_shared_worker
    else
      DiscourseVips::Client.use_private_worker
    end
  end

  it "runs concurrent instances on distinct sockets without PID file collisions" do
    first_socket = File.join(@rails_root, "vips-1", "sock")
    second_socket = File.join(@rails_root, "vips-2", "sock")
    first = described_class.new(0, rails_root: @rails_root, socket_path: first_socket)
    second = described_class.new(0, rails_root: @rails_root, socket_path: second_socket)

    first.start
    second.start

    expect(first.alive?).to eq(true)
    expect(second.alive?).to eq(true)
    expect(File.exist?(first_socket)).to eq(true)
    expect(File.exist?(second_socket)).to eq(true)
    expect(File.exist?(first.pid_file)).to eq(false)

    first.stop
    second.stop

    expect(File.exist?(first_socket)).to eq(false)
    expect(File.exist?(second_socket)).to eq(false)
  ensure
    first&.stop
    second&.stop
  end

  it "starts and talks to the shared worker on an explicit socket path" do
    socket_path = File.join(@rails_root, "vips-shared", "sock")

    version = described_class.start(socket_path:)

    expect(version).to match(/\A\d+\.\d+\.\d+/)
    expect(File.exist?(socket_path)).to eq(true)
  end
end
