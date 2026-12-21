# frozen_string_literal: true

started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
%w[boot migrate pending clone].each do |phase|
  Rake::Task.define_task("timing:#{phase}") do
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    puts format("Database %s: %.3fs", phase, now - started)
    started = now
  end
end
