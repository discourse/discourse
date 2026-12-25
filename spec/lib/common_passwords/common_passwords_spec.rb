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
    end

    it "returns true if password is in the common passwords list" do
      expect(described_class.common_password?("0123456789")).to eq(true)
    end

    it "loads the password file once in memory without querying Redis" do
      original_passwords = described_class.instance_variable_get(:@passwords)
      described_class.instance_variable_set(:@passwords, nil)
      File
        .expects(:readlines)
        .with(described_class::PASSWORD_FILE, chomp: true)
        .once
        .returns(["0123456789"])
      Discourse.redis.without_namespace.expects(:sismember).never

      expect(described_class.common_password?("0123456789")).to eq(true)
      expect(described_class.common_password?("uncommonPassword")).to eq(false)
    ensure
      described_class.instance_variable_set(:@passwords, original_passwords)
    end
  end

  describe "missing password file" do
    it "tolerates it" do
      original_passwords = described_class.instance_variable_get(:@passwords)
      described_class.instance_variable_set(:@passwords, nil)
      File.stubs(:readlines).with(described_class::PASSWORD_FILE, chomp: true).raises(Errno::ENOENT)
      expect(described_class.common_password?("0123456789")).to eq(false)
    ensure
      described_class.instance_variable_set(:@passwords, original_passwords)
    end
  end
end
