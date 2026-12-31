# frozen_string_literal: true

RSpec.describe FastImage do
  before do
    FinalDestination::SSRFDetector.allow_ip_lookups_in_test!
    WebMock.enable!(except: [:final_destination])
  end

  after do
    WebMock.enable!
    FinalDestination::SSRFDetector.disallow_ip_lookups_in_test!
  end

  it "verifies the certificate of https endpoints" do
    http = FinalDestination::HTTP.new("example.com", 443)
    FinalDestination::HTTP.stubs(:new).returns(http)
    http.stubs(:request_get)

    described_class.type("https://example.com/image.png")

    expect(http.verify_mode).to eq(OpenSSL::SSL::VERIFY_PEER)
  end

  it "should filter endpoint hostname through our SSRF detector and return null object" do
    stub_ip_lookup("example.com", %W[0.0.0.0])

    expect(described_class.type("http://example.com")).to eq(nil)
  end

  it "should send the right request if endpoint hostname resolves to a public ip address" do
    stub_ip_lookup("example.com", %W[52.125.123.12])

    success = Class.new(StandardError)
    TCPSocket
      .stubs(:open)
      .with do |addr|
        FinalDestination::Connector.token?(addr) &&
          FinalDestination::Connector.addresses(addr) == %w[52.125.123.12]
      end
      .once
      .raises(success)

    expect { described_class.type("http://example.com") }.to raise_error(success)
  end

  it "blocks unapproved ports on allowlisted internal hosts before connecting" do
    GlobalSetting.stubs(:allowed_internal_hosts).returns("storage.internal.test")
    FinalDestination::HTTP.expects(:new).never

    expect(described_class.type("http://storage.internal.test:9200/hotlinked.png")).to eq(nil)
  end
end
