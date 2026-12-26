# frozen_string_literal: true

require_relative "worker"

worker = TurboTests::Worker.new(UNIXSocket.for_fd(3))
exit(worker.run)
