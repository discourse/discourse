# frozen_string_literal: true

RSpec.describe CommonPasswords do
  it "the passwords file should exist" do
    expect(File.exist?(described_class::PASSWORD_FILE)).to eq(true)
  end

  describe "#common_password?" do
    subject(:common_password) { described_class.common_password? @password }

    it "returns false if password isn't in the common passwords list" do
      described_class.stubs(:password_list).returns(stub_everything(include?: false))
      @password = "uncommonPassword"
      expect(common_password).to eq(false)
    end

    it "returns false if password is nil" do
      described_class.expects(:password_list).never
      @password = nil
      expect(common_password).to eq(false)
    end

    it "returns false if password is blank" do
      described_class.expects(:password_list).never
      @password = ""
      expect(common_password).to eq(false)
    end

    it "returns true if password is in the common passwords list" do
      described_class.stubs(:password_list).returns(stub_everything(include?: true))
      @password = "password"
      expect(common_password).to eq(true)
    end
  end

  describe "#password_list" do
    before { described_class.reset_password_list! }
    after { described_class.reset_password_list! }

    it "loads the passwords file once into a frozen set" do
      File
        .expects(:readlines)
        .with(described_class::PASSWORD_FILE, chomp: true)
        .once
        .returns(%w[0123456789 password123])

      list = described_class.password_list
      expect(list).to be_a(Set)
      expect(list).to be_frozen
      expect(described_class.password_list).to equal(list)
      expect(described_class.common_password?("0123456789")).to eq(true)
      expect(described_class.common_password?("unique_secure_password")).to eq(false)
    end
  end

  describe "missing password file" do
    before { described_class.reset_password_list! }
    after { described_class.reset_password_list! }

    it "tolerates it and recovers once the file becomes available after backoff" do
      now = 100.0
      Process.stubs(:clock_gettime).with(Process::CLOCK_MONOTONIC).returns(now)
      File.stubs(:readlines).with(described_class::PASSWORD_FILE, chomp: true).raises(Errno::ENOENT)

      expect(described_class.common_password?("0123456789")).to eq(false)

      Process.stubs(:clock_gettime).with(Process::CLOCK_MONOTONIC).returns(now + 30.0)
      File
        .stubs(:readlines)
        .with(described_class::PASSWORD_FILE, chomp: true)
        .returns(%w[0123456789])
      expect(described_class.common_password?("0123456789")).to eq(false)

      Process.stubs(:clock_gettime).with(Process::CLOCK_MONOTONIC).returns(now + 61.0)
      expect(described_class.common_password?("0123456789")).to eq(true)
    end
  end
end
