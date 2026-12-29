# frozen_string_literal: true

RSpec.describe IpListSettingValidator do
  subject(:validator) { described_class.new }

  describe "#valid_value?" do
    it "accepts blank settings, addresses, ranges and delimited lists" do
      valid = [
        "",
        "1.2.3.4",
        "198.51.100.0/24",
        "2001:db8::/32",
        "1.2.3.4|5.6.7.0/24",
        "1.2.3.4|",
        "192.0.2.1\n2001:db8::/32",
        "192.0.2.1, 198.51.100.0/24",
        "0.0.0.0/0|::/0",
      ]
      valid.each { |value| expect(validator.valid_value?(value)).to eq(true), value.inspect }
    end

    it "rejects malformed lists, zone ids and the key-only default token" do
      invalid = %w[bogus 1.2.3.4|bogus 1.2.3.4/33 localhost | fe80::1%eth0 default] + [" || "]
      invalid.each { |value| expect(validator.valid_value?(value)).to eq(false), value.inspect }
      expect(validator.error_message).to eq(I18n.t("site_settings.errors.invalid_ip_address"))
    end

    it "rejects more than the maximum number of entries with a specific message" do
      max = described_class::DEFAULT_MAX_ENTRIES
      too_many = (0..max).map { |index| "10.0.0.#{index}" }.join("|")
      expect(validator.valid_value?(too_many)).to eq(false)
      expect(validator.error_message).to eq(
        I18n.t("site_settings.errors.too_many_ip_addresses", max:),
      )
    end
  end
end
