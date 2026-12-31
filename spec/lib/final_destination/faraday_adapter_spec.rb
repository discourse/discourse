# frozen_string_literal: true

RSpec.describe FinalDestination::FaradayAdapter do
  before { WebMock.enable!(except: [:final_destination]) }
  after { WebMock.enable! }

  def configure(timeout: nil, **ssl)
    described_class.new.build_connection(
      url: URI("https://example.com"),
      ssl: Faraday::SSLOptions.from(ssl),
      request: Faraday::RequestOptions.new(timeout: timeout),
    )
  end

  it "is the adapter for connections that do not name one" do
    expect(Faraday.new.builder.adapter.klass).to eq(described_class)
  end

  it "refuses a host that resolves only to private addresses" do
    FinalDestination::SSRFDetector.allow_ip_lookups_in_test!
    FinalDestination::SSRFDetector.stubs(:lookup_ips).returns(%w[127.0.0.1])

    expect { Faraday.get("http://internal.test/") }.to raise_error(Faraday::ConnectionFailed)
  ensure
    FinalDestination::SSRFDetector.disallow_ip_lookups_in_test!
  end

  it "uses the request timeout as the total deadline" do
    http = configure(timeout: 300)
    expect(http.total_timeout).to eq(300)
  end

  it "verifies certificates by default" do
    http = configure

    expect(http.verify_mode).to eq(OpenSSL::SSL::VERIFY_PEER)
    expect(http.allow_unverified_tls).to be_falsey
  end

  it "allows a connection to opt out of certificate verification" do
    http = configure(verify: false)

    expect(http.verify_mode).to eq(OpenSSL::SSL::VERIFY_NONE)
    expect(http.allow_unverified_tls).to eq(true)
  end

  it "allows a connection to opt out of hostname verification" do
    http = configure(verify_hostname: false)

    expect(http.verify_hostname).to eq(false)
    expect(http.allow_unverified_tls).to eq(true)
  end
end
