# frozen_string_literal: true

RSpec.describe RemoteImage do
  describe ".size_and_animated" do
    def stub_image(fixture)
      url = "https://example.com/#{fixture}"
      stub_request(:get, url).to_return(status: 200, body: file_from_fixtures(fixture).read)
      url
    end

    # mimics FinalDestination#get streaming a response in chunks until told to stop
    def stream_in_chunks(fixture, chunk_size, then_raise: nil)
      chunks = file_from_fixtures(fixture).read.b.scan(/.{1,#{chunk_size}}/m)
      destination = Object.new
      destination.define_singleton_method(:get) do |&block|
        completed =
          chunks.all? do |chunk|
            catch(:done) do
              block.call(nil, chunk, nil)
              true
            end
          end
        raise then_raise if completed && then_raise
      end
      FinalDestination.stubs(:new).returns(destination)
      "https://example.com/#{fixture}"
    end

    it "reads the size and animation of animated images" do
      expect(described_class.size_and_animated(stub_image("animated.gif"))).to eq(
        [[320, 320], true],
      )
      expect(described_class.size_and_animated(stub_image("animated.webp"))).to eq(
        [[250, 250], true],
      )
    end

    it "returns a nil animated flag for formats that can't be animated" do
      expect(described_class.size_and_animated(stub_image("logo.jpg"))).to eq([[512, 512], nil])
    end

    it "reads static images whose stream ends between two parses" do
      url = stream_in_chunks("static.gif", 1)

      expect(described_class.size_and_animated(url)).to eq([[2, 1], false])
    end

    it "stops reading past the maximum image size" do
      url = stream_in_chunks("animated.gif", 256)

      SiteSetting.max_image_size_kb = 1
      expect(described_class.size_and_animated(url)).to eq([[320, 320], nil])
    end

    it "keeps what was read before the connection dropped" do
      url = stream_in_chunks("static.gif", 40, then_raise: EOFError)

      expect(described_class.size_and_animated(url)).to eq([[2, 1], false])
    end

    it "returns nils when the image can't be fetched" do
      stub_request(:get, "https://example.com/missing.gif").to_return(status: 404)
      stub_request(:get, "https://example.com/refused.gif").to_raise(Errno::ECONNREFUSED)
      too_long = "https://example.com/#{"a" * UrlHelper::MAX_URL_LENGTH}.gif"

      expect(described_class.size_and_animated("https://example.com/missing.gif")).to eq([nil, nil])
      expect(described_class.size_and_animated("https://example.com/refused.gif")).to eq([nil, nil])
      expect(described_class.size_and_animated(too_long)).to eq([nil, nil])
    end

    it "doesn't swallow unexpected errors" do
      url = stub_image("animated.gif")
      FastImage.stubs(:new).raises(NoMethodError)

      expect { described_class.size_and_animated(url) }.to raise_error(NoMethodError)
    end

    it "stops reading responses that aren't images" do
      url = "https://example.com/page"
      stub_request(:get, url).to_return(status: 200, body: "<html>#{"a" * 2.kilobytes}</html>")

      expect(described_class.size_and_animated(url)).to eq([nil, nil])
    end

    it "does not probe an unapproved port on an allowlisted internal host" do
      GlobalSetting.stubs(:allowed_internal_hosts).returns("storage.internal.test")
      direct_url = "http://storage.internal.test:9200/hotlinked.png"
      stub_request(:get, direct_url).to_return(
        status: 200,
        body: file_from_fixtures("logo.jpg").read,
      )

      expect(described_class.size_and_animated(direct_url)).to eq([nil, nil])
      expect(WebMock).not_to have_requested(:get, direct_url)
    end

    it "does not probe an unapproved port on the site host" do
      site_port_url = "http://#{URI(Discourse.base_url).hostname}:7777/hotlinked.png"
      stub_request(:get, site_port_url).to_return(
        status: 200,
        body: file_from_fixtures("logo.jpg").read,
      )

      expect(described_class.size_and_animated(site_port_url)).to eq([nil, nil])
      expect(WebMock).not_to have_requested(:get, site_port_url)
    end

    it "does not follow a redirect to an unapproved port on an exempt host" do
      GlobalSetting.stubs(:allowed_internal_hosts).returns("::1")
      redirect_url = "https://example.com/redirect.png"
      ipv6_target = "http://[::1]:9200/internal.png"
      stub_request(:get, redirect_url).to_return(status: 302, headers: { location: ipv6_target })
      stub_request(:get, ipv6_target).to_return(
        status: 200,
        body: file_from_fixtures("logo.jpg").read,
      )

      expect(described_class.size_and_animated(redirect_url)).to eq([nil, nil])
      expect(WebMock).to have_requested(:get, redirect_url).once
      expect(WebMock).not_to have_requested(:get, ipv6_target)
    end

    it "does not probe nonstandard HTTPS ports" do
      custom_port_url = "https://example.com:8443/hotlinked.png"
      stub_request(:get, custom_port_url).to_return(
        status: 200,
        body: file_from_fixtures("logo.jpg").read,
      )

      expect(described_class.size_and_animated(custom_port_url)).to eq([nil, nil])
      expect(WebMock).not_to have_requested(:get, custom_port_url)
    end

    it "does not probe IP literals" do
      ip_literal_url = "http://104.25.152.10/hotlinked.png"
      stub_request(:get, ip_literal_url).to_return(
        status: 200,
        body: file_from_fixtures("logo.jpg").read,
      )

      expect(described_class.size_and_animated(ip_literal_url)).to eq([nil, nil])
      expect(WebMock).not_to have_requested(:get, ip_literal_url)
    end

    it "probes an exempt host on standard HTTP and HTTPS ports" do
      GlobalSetting.stubs(:allowed_internal_hosts).returns("storage.internal.test")
      http_url = "http://storage.internal.test/hotlinked.png"
      https_url = "https://storage.internal.test/hotlinked.png"
      stub_request(:get, http_url).to_return(status: 200, body: file_from_fixtures("logo.jpg").read)
      stub_request(:get, https_url).to_return(
        status: 200,
        body: file_from_fixtures("logo.jpg").read,
      )

      expect(described_class.size_and_animated(http_url)).to eq([[512, 512], nil])
      expect(described_class.size_and_animated(https_url)).to eq([[512, 512], nil])
    end

    it "probes an exempt host on the configured s3_endpoint port" do
      SiteSetting.s3_endpoint = "http://minio.local:9000"
      GlobalSetting.stubs(:allowed_internal_hosts).returns("minio.local")
      s3_url = "http://minio.local:9000/hotlinked.png"
      stub_request(:get, s3_url).to_return(status: 200, body: file_from_fixtures("logo.jpg").read)

      expect(described_class.size_and_animated(s3_url)).to eq([[512, 512], nil])
    end
  end
end
