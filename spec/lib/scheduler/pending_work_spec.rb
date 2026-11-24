# frozen_string_literal: true

RSpec.describe Scheduler::PendingWork do
  it "accepts work in a child forked while the parent holds the gate" do
    child = nil
    status =
      described_class.when_idle(timeout: 0) do
        child = fork { exit!(described_class.run { true }) }
        _, child_status = Timeout.timeout(5) { Process.wait2(child) }
        child = nil
        child_status
      end

    expect(status).to be_success
  ensure
    if child
      Process.kill("KILL", child)
      Process.waitpid(child)
    end
  end
end
