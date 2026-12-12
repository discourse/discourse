# frozen_string_literal: true

RSpec.describe IpListSettingValidator do
  subject(:validator) { described_class.new() }

  describe "#valid_value?" do
    it { expect(validator.valid_value?("")).to eq true }
    it { expect(validator.valid_value?("1.2.3.4")).to eq true }
    it { expect(validator.valid_value?("198.51.100.0/24")).to eq true }
    it { expect(validator.valid_value?("2001:db8::/32")).to eq true }
    it { expect(validator.valid_value?("1.2.3.4|5.6.7.0/24")).to eq true }
    it { expect(validator.valid_value?("1.2.3.4|")).to eq true }
    it { expect(validator.valid_value?("bogus")).to eq false }
    it { expect(validator.valid_value?("1.2.3.4|bogus")).to eq false }
    it { expect(validator.valid_value?("1.2.3.4/33")).to eq false }
    it { expect(validator.valid_value?("localhost")).to eq false }
    it { expect(validator.valid_value?("|")).to eq false } # malformed; blank is how to allow none
    it { expect(validator.valid_value?(" || ")).to eq false }
    it { expect(validator.valid_value?("fe80::1%eth0")).to eq false }
    it { expect(validator.valid_value?("192.0.2.1, 198.51.100.0/24")).to eq true }
    it { expect(validator.valid_value?("0.0.0.0/0|::/0")).to eq true }
    it { expect(validator.valid_value?("default")).to eq false }

    it "rejects more than the maximum number of entries with a specific message" do
      too_many =
        (0..IpListSettingValidator::DEFAULT_MAX_ENTRIES).map { |i| "10.0.0.#{i}" }.join("|")
      expect(validator.valid_value?(too_many)).to eq false
      expect(validator.error_message).to eq(
        I18n.t(
          "site_settings.errors.too_many_ip_addresses",
          max: IpListSettingValidator::DEFAULT_MAX_ENTRIES,
        ),
      )
    end
  end

  describe "#error_message" do
    it "returns invalid ip address error" do
      expect(validator.error_message).to eq(I18n.t("site_settings.errors.invalid_ip_address"))
    end
  end
end
