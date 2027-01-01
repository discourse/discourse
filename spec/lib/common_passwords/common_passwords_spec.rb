# frozen_string_literal: true

RSpec.describe CommonPasswords do
  it "the passwords file should exist" do
    expect(File.exist?(described_class::PASSWORD_FILE)).to eq(true)
  end

  describe ".common_password?" do
    it "returns false if password isn't in the common passwords list" do
      expect(described_class.common_password?("uncommonPassword")).to eq(false)
    end

    it "returns false if password is nil" do
      expect(described_class.common_password?(nil)).to eq(false)
    end

    it "returns false if password is blank" do
      expect(described_class.common_password?("")).to eq(false)
      expect(described_class.common_password?("   ")).to eq(false)
    end

    it "returns true if password is in the common passwords list" do
      expect(described_class.common_password?("0123456789")).to eq(true)
    end

    context "with an isolated password file" do
      around do |example|
        Dir.mktmpdir do |dir|
          stub_const(described_class, :PASSWORD_FILE, File.join(dir, "common-passwords.txt")) do
            described_class.reset!
            example.run
          end
        ensure
          described_class.reset!
        end
      end

      it "caches the loaded passwords in memory across lookups" do
        File.write(described_class::PASSWORD_FILE, "0123456789\n")

        expect(described_class.common_password?("0123456789")).to eq(true)

        File.delete(described_class::PASSWORD_FILE)

        expect(described_class.common_password?("0123456789")).to eq(true)
        expect(described_class.common_password?("uncommonPassword")).to eq(false)
      end

      it "tolerates a missing password file and recovers after the retry interval" do
        now = 100.0
        allow(Process).to receive(:clock_gettime).and_call_original
        allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) { now }

        expect(described_class.common_password?("0123456789")).to eq(false)

        File.write(described_class::PASSWORD_FILE, "0123456789\n")

        now += 30.0
        expect(described_class.common_password?("0123456789")).to eq(false)

        now += 31.0
        expect(described_class.common_password?("0123456789")).to eq(true)
      end
    end
  end

  describe ".preload!" do
    around do |example|
      Dir.mktmpdir do |dir|
        stub_const(described_class, :PASSWORD_FILE, File.join(dir, "common-passwords.txt")) do
          described_class.reset!
          example.run
        end
      ensure
        described_class.reset!
      end
    end

    it "loads the password file into memory before lookup" do
      File.write(described_class::PASSWORD_FILE, "0123456789\n")

      described_class.preload!
      File.delete(described_class::PASSWORD_FILE)

      expect(described_class.common_password?("0123456789")).to eq(true)
      expect(described_class.common_password?("uncommonPassword")).to eq(false)
    end

    it "tolerates a missing password file" do
      expect { described_class.preload! }.not_to raise_error
      expect(described_class.common_password?("0123456789")).to eq(false)
    end
  end
end
