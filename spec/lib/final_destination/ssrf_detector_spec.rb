# frozen_string_literal: true

describe FinalDestination::SSRFDetector do
  describe "site setting parsing" do
    it "can parse the blocked_ip_blocks and allowed_internal_hosts settings when the delimiter is pipe" do
      SiteSetting.blocked_ip_blocks = "13.134.89.0/24|73.234.19.0/30\n"
      GlobalSetting.stubs(:allowed_internal_hosts).returns("awesomesauce.com\n|goodbye.net")

      expect(described_class.blocked_ip_blocks).to eq(%w[13.134.89.0/24 73.234.19.0/30])
      expect(described_class.allowed_internal_hosts).to eq(
        [
          "test.localhost", # Discourse.base_url
          "awesomesauce.com",
          "goodbye.net",
        ],
      )
    end

    it "can parse the blocked_ip_blocks and allowed_internal_hosts settings when the delimiter is newline" do
      SiteSetting.blocked_ip_blocks = "13.134.89.0/24\n73.234.19.0/30\n\n"
      GlobalSetting.stubs(:allowed_internal_hosts).returns("awesomesauce.com\n\ngoodbye.net\n\n")

      expect(described_class.blocked_ip_blocks).to eq(%w[13.134.89.0/24 73.234.19.0/30])
      expect(described_class.allowed_internal_hosts).to eq(
        [
          "test.localhost", # Discourse.base_url
          "awesomesauce.com",
          "goodbye.net",
        ],
      )
    end

    it "ignores invalid IP blocks" do
      SiteSetting.blocked_ip_blocks = "2001:abc:de::/48|notanip"
      expect(described_class.blocked_ip_blocks).to eq(%w[2001:abc:de::/48])
    end
  end

  describe ".ip_allowed?" do
    it "returns false for blocked IPs" do
      SiteSetting.blocked_ip_blocks = "98.0.0.0/8|78.13.47.0/24|9001:82f3::/32"
      expect(described_class.ip_allowed?("98.23.19.111")).to eq(false)
      expect(described_class.ip_allowed?("9001:82f3:8873::3")).to eq(false)
    end

    it "returns false for '0.0.0.0'" do
      expect(described_class.ip_allowed?("0.0.0.0")).to eq(false)
    end

    it "returns false for '10.0.0.0'" do
      expect(described_class.ip_allowed?("10.0.0.0")).to eq(false)
    end

    it "returns false for '127.0.0.0'" do
      expect(described_class.ip_allowed?("127.0.0.0")).to eq(false)
    end

    it "returns false for '172.31.100.31'" do
      expect(described_class.ip_allowed?("172.31.100.31")).to eq(false)
    end

    it "returns false for '255.255.255.255'" do
      expect(described_class.ip_allowed?("255.255.255.255")).to eq(false)
    end

    it "returns false for '::1'" do
      expect(described_class.ip_allowed?("::1")).to eq(false)
    end

    it "returns false for '::'" do
      expect(described_class.ip_allowed?("::")).to eq(false)
    end

    it "returns false for private IPv4-mapped IPv6 addresses" do
      expect(described_class.ip_allowed?("::ffff:172.31.100.31")).to eq(false)
      expect(described_class.ip_allowed?("::ffff:0.0.0.0")).to eq(false)
    end

    it "returns false for the '3fff::/20' documentation range" do
      expect(described_class.ip_allowed?("3fff::1")).to eq(false)
      expect(described_class.ip_allowed?("3fff:fff:ffff::1")).to eq(false)
    end

    it "returns false for the '5f00::/16' SRv6 SID range" do
      expect(described_class.ip_allowed?("5f00::1")).to eq(false)
      expect(described_class.ip_allowed?("5f00:ffff:ffff:ffff:ffff:ffff:ffff:ffff")).to eq(false)
    end

    it "returns false for the '100:0:0:1::/64' dummy range" do
      expect(described_class.ip_allowed?("100:0:0:1::1")).to eq(false)
      expect(described_class.ip_allowed?("100:0:0:1:ffff:ffff:ffff:ffff")).to eq(false)
    end

    it "returns true for an address outside those ranges" do
      expect(described_class.ip_allowed?("3fff:1000::1")).to eq(true)
      expect(described_class.ip_allowed?("2606:2800:220:1:248:1893:25c8:1946")).to eq(true)
    end

    it "returns true for public IPv4-mapped IPv6 addresses" do
      expect(described_class.ip_allowed?("::ffff:52.52.167.244")).to eq(true)
    end
  end

  describe ".host_bypasses_checks?" do
    it "returns true for URLs when allowed_internal_hosts allows the host" do
      GlobalSetting.stubs(:allowed_internal_hosts).returns("allowedhost1.com|allowedhost2.com")
      expect(described_class.host_bypasses_checks?("allowedhost1.com")).to eq(true)
      expect(described_class.host_bypasses_checks?("allowedhost2.com")).to eq(true)
    end

    it "returns false for other hosts" do
      expect(described_class.host_bypasses_checks?("otherhost.com")).to eq(false)
    end

    it "returns true for the base uri" do
      SiteSetting.force_hostname = "final-test.example.com"
      expect(described_class.host_bypasses_checks?("final-test.example.com")).to eq(true)
    end

    it "returns true for the global S3 CDN url" do
      GlobalSetting.stubs(:s3_cdn_url).returns("https://s3.example.com")
      expect(described_class.host_bypasses_checks?("s3.example.com")).to eq(true)
    end

    it "returns false for a site-setting S3 CDN url" do
      SiteSetting.enable_s3_uploads = true
      SiteSetting.s3_cdn_url = "https://s3.example.com"
      expect(described_class.host_bypasses_checks?("s3.example.com")).to eq(false)
    end

    it "returns true for the CDN url" do
      GlobalSetting.stubs(:cdn_url).returns("https://cdn.example.com/discourse")
      expect(described_class.host_bypasses_checks?("cdn.example.com")).to eq(true)
    end
  end

  describe ".lookup_and_filter_ips" do
    it "returns a fake response in tests" do
      expect(described_class.lookup_and_filter_ips("example.com")).to eq(["1.2.3.4"])
    end

    it "correctly filters private and blocked IPs" do
      SiteSetting.blocked_ip_blocks = "9.10.11.12/24"
      described_class.stubs(:lookup_ips).returns(%w[127.0.0.1 5.6.7.8 9.10.11.12])
      expect(described_class.lookup_and_filter_ips("example.com")).to eq(["5.6.7.8"])
    end

    it "raises an exception if all IPs are blocked" do
      described_class.stubs(:lookup_ips).returns(["127.0.0.1"])
      expect { described_class.lookup_and_filter_ips("example.com") }.to raise_error(
        described_class::DisallowedIpError,
      )
    end

    it "raises an exception if lookup fails" do
      described_class.stubs(:lookup_ips).raises(SocketError)
      expect { described_class.lookup_and_filter_ips("example.com") }.to raise_error(
        described_class::LookupFailedError,
      )
    end

    it "bypasses filtering for allowlisted hosts" do
      GlobalSetting.stubs(:allowed_internal_hosts).returns("example.com")
      described_class.stubs(:lookup_ips).returns(["127.0.0.1"])
      expect(described_class.lookup_and_filter_ips("example.com")).to eq(["127.0.0.1"])
    end
  end
end
