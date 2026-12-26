# frozen_string_literal: true

require_relative "preloader"

exit(TurboTests::Preloader.new(UNIXSocket.for_fd(3), UNIXSocket.for_fd(4)).run)
