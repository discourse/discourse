# frozen_string_literal: true

RSpec.describe SignalTrapLogger do
  describe "#log" do
    it "queues messages for the logging thread" do
      fake_logger = FakeLogger.new

      SignalTrapLogger.instance.log(fake_logger, "message 1", level: :error)

      # Ensures that thread doesn't die even if an error is encountered
      SignalTrapLogger.instance.log(fake_logger, "error", level: :abcdes)

      SignalTrapLogger.instance.log(fake_logger, "message 2", level: :info)

      wait_for { fake_logger.errors.size == 1 && fake_logger.infos.size == 1 }

      expect(fake_logger.errors).to eq(["message 1"])
      expect(fake_logger.infos).to eq(["message 2"])
    end

    it "keeps delivering messages after a timed-out quiesce_for_fork" do
      started = Queue.new
      release = Queue.new
      delivered = Queue.new

      slow_logger =
        Class
          .new do
            define_method(:info) do |msg|
              if msg == "slow"
                started << true
                release.pop
              end
              delivered << msg
            end
          end
          .new

      SignalTrapLogger.instance.log(slow_logger, "slow", level: :info)
      expect(started.pop(timeout: 5)).to eq(true)

      expect(SignalTrapLogger.instance.quiesce_for_fork(timeout: 0.05)).to eq(false)

      release << true
      expect(delivered.pop(timeout: 5)).to eq("slow")

      SignalTrapLogger.instance.log(slow_logger, "after", level: :info)
      expect(delivered.pop(timeout: 5)).to eq("after")
    ensure
      release&.push(true)
    end
  end
end
