# frozen_string_literal: true

RSpec.describe Onebox::Helpers do
  describe ".truncate" do
    let(:test_string) { "Chops off on spaces" }

    it { expect(described_class.truncate(test_string)).to eq(test_string) }
    it { expect(described_class.truncate(test_string, 5)).to eq("Chops...") }
    it { expect(described_class.truncate(test_string, 7)).to eq("Chops...") }
    it { expect(described_class.truncate(test_string, 9)).to eq("Chops off...") }
    it { expect(described_class.truncate(test_string, 10)).to eq("Chops off...") }
    it { expect(described_class.truncate(test_string, 100)).to eq("Chops off on spaces") }
    it { expect(described_class.truncate(" #{test_string} ", 6)).to eq(" Chops...") }
  end

  describe ".count_lines" do
    it { expect(described_class.count_lines("")).to eq(0) }
    it { expect(described_class.count_lines("a")).to eq(1) }
    it { expect(described_class.count_lines("a\n")).to eq(1) }
    it { expect(described_class.count_lines("a\n\nb")).to eq(3) }
  end

  describe ".slice_lines" do
    let(:text) { "1\n2\n3\n4" }

    it { expect(described_class.slice_lines(text, from: 2, to: 3)).to eq(%W[2\n 3\n]) }
    it { expect(described_class.slice_lines(text, from: 3, to: 9)).to eq(%W[3\n 4]) }
    it { expect(described_class.slice_lines(text, from: 9, to: 10)).to eq([]) }
    it { expect(described_class.slice_lines(text, from: 3, to: 2)).to eq([]) }
  end

  describe "fetch_response" do
    around do |example|
      previous_options = Onebox.options.to_h
      Onebox.options = { max_download_kb: 1 }

      stub_request(:get, "http://example.com/large-file").to_return(
        status: 200,
        body: onebox_response("slides"),
      )

      example.run

      Onebox.options = previous_options
    end

    it "raises an exception when responses are larger than our limit" do
      expect { described_class.fetch_response("http://example.com/large-file") }.to raise_error(
        Onebox::Helpers::DownloadTooLarge,
      )
    end

    it "returns the body of the response when size of response body exceeds the limit and `raise_error_when_response_too_large` has been set to `false`" do
      expect(
        described_class.fetch_response(
          "http://example.com/large-file",
          raise_error_when_response_too_large: false,
        ),
      ).to eq(onebox_response("slides"))
    end

    it "raises an exception when private url requested" do
      FinalDestination::TestHelper.stub_to_fail do
        expect { described_class.fetch_response("http://example.com/large-file") }.to raise_error(
          FinalDestination::SSRFDetector::DisallowedIpError,
        )
      end
    end

    it "rejects an unapproved port on an allowlisted internal host" do
      SiteSetting.s3_endpoint = "http://minio.local:9000"
      GlobalSetting.stubs(:allowed_internal_hosts).returns("minio.local")
      internal_url = "http://minio.local:9200/oembed.json"
      stub_request(:get, internal_url).to_return(status: 200, body: "internal")

      expect { described_class.fetch_response(internal_url) }.to raise_error(
        FinalDestination::SSRFError,
      )
      expect(WebMock).not_to have_requested(:get, internal_url)
    end

    it "keeps certificate verification on for reconnections" do
      stub_request(:get, "https://example.com/").to_return(status: 200, body: "ok")
      http = FinalDestination::HTTP.new("example.com", 443)
      FinalDestination::HTTP.stubs(:new).returns(http)

      expect(described_class.fetch_response("https://example.com/")).to eq("ok")
      expect(http.verify_mode).to eq(OpenSSL::SSL::VERIFY_PEER)
    end

    it "fetches an allowlisted internal host on its configured S3 port" do
      SiteSetting.s3_endpoint = "http://minio.local:9000"
      GlobalSetting.stubs(:allowed_internal_hosts).returns("minio.local")
      url = "http://minio.local:9000/oembed.json"
      stub_request(:get, url).to_return(status: 200, body: "oembed")

      expect(described_class.fetch_response(url)).to eq("oembed")
    end

    it "rejects redirects to an unapproved port on an allowlisted internal host" do
      SiteSetting.s3_endpoint = "http://minio.local:9000"
      GlobalSetting.stubs(:allowed_internal_hosts).returns("minio.local")
      url = "https://example.com/oembed"
      internal_url = "http://minio.local:9200/oembed.json"
      stub_request(:get, url).to_return(status: 302, headers: { location: internal_url })
      stub_request(:get, internal_url).to_return(status: 200, body: "internal")

      expect { described_class.fetch_response(url) }.to raise_error(FinalDestination::SSRFError)
      expect(WebMock).not_to have_requested(:get, internal_url)
    end
  end

  describe "fetch_html_doc" do
    it "can handle unicode URIs" do
      uri = "https://www.reddit.com/r/UFOs/comments/k18ukd/𝗨𝗙𝗢_𝗱𝗿𝗼𝗽𝘀_𝗰𝗼𝘄_𝘁𝗵𝗿𝗼𝘂𝗴𝗵_𝗯𝗮𝗿𝗻_𝗿𝗼𝗼𝗳/"
      stub_request(:get, uri).to_return(status: 200, body: "<!DOCTYPE html><p>success</p>")

      expect(described_class.fetch_html_doc(uri).to_s).to match("success")
    end

    it "does not raise an error when response body exceeds Onebox's `max_download_kb` limit" do
      previous_options = Onebox.options.to_h
      Onebox.options = previous_options.merge(max_download_kb: 1)

      stub_request(:get, "http://example.com/large-file").to_return(
        status: 200,
        body: onebox_response("slides"),
      )

      expect(described_class.fetch_html_doc("http://example.com/large-file").to_s).to include(
        "ECMAScript 2015 by David Leonard",
      )
    ensure
      Onebox.options = previous_options
    end

    context "with canonical link" do
      let(:uri) { "https://www.example.com" }

      it "follows canonical link" do
        stub_request(:get, uri).to_return(
          status: 200,
          body: "<!DOCTYPE html><link rel='canonical' href='http://foobar.com/'/><p>invalid</p>",
        )
        stub_request(:get, "http://foobar.com").to_return(
          status: 200,
          body: "<!DOCTYPE html><p>success</p>",
        )
        stub_request(:head, "http://foobar.com").to_return(status: 200, body: "")

        expect(described_class.fetch_html_doc(uri).to_s).to match("success")
      end

      it "does not follow canonical link pointing at localhost" do
        WebMock.enable!(except: [:final_destination])
        html = "<!DOCTYPE html><link rel='canonical' href='http://localhost/test'/><p>success</p>"
        described_class.expects(:fetch_response).with(uri, anything).returns(html)
        FinalDestination::SSRFDetector
          .expects(:lookup_ips)
          .with("localhost", anything)
          .returns(["127.0.0.1"])
        TCPSocket.expects(:open).never

        expect(described_class.fetch_html_doc(uri).to_s).to match("success")
      ensure
        WebMock.enable!
      end

      context "when canonical link contains non-ASCII characters" do
        before do
          stub_request(:get, uri).to_return(
            status: 200,
            body:
              "<!DOCTYPE html><link rel='canonical' href='http://foobar.com/héhé'/><p>invalid</p>",
          )
          stub_request(:get, "http://foobar.com/héhé").to_return(
            status: 200,
            body: "<!DOCTYPE html><p>success</p>",
          )
          stub_request(:head, "http://foobar.com/héhé").to_return(status: 200, body: "")
        end

        it "does not break" do
          expect(described_class.fetch_html_doc(uri).to_s).to match("success")
        end
      end
    end
  end

  describe ".fetch_content_length" do
    it "keeps certificate verification on for reconnections" do
      stub_request(:head, "https://example.com/file.pdf").to_return(
        status: 200,
        headers: {
          "Content-Length" => "1024",
        },
      )
      http = FinalDestination::HTTP.new("example.com", 443)
      FinalDestination::HTTP.stubs(:new).returns(http)

      expect(described_class.fetch_content_length("https://example.com/file.pdf")).to eq(1024)
      expect(http.verify_mode).to eq(OpenSSL::SSL::VERIFY_PEER)
    end

    it "does not connect to private IP" do
      uri = "https://www.example.com"
      FinalDestination::TestHelper.stub_to_fail do
        expect { described_class.fetch_content_length(uri) }.to raise_error(
          FinalDestination::SSRFDetector::DisallowedIpError,
        )
      end
    end
  end

  describe "redirects" do
    describe "redirect limit" do
      before do
        codes = [301, 302, 303, 307, 308]

        (1..6).each do |i|
          code = codes.pop || 302
          stub_request(:get, "https://httpbin.org/redirect/#{i}").to_return(
            status: code,
            body: "",
            headers: {
              location: "https://httpbin.org/redirect/#{i - 1}",
            },
          )
        end

        stub_request(:get, "https://httpbin.org/redirect/0").to_return(
          status: 200,
          body: "<!DOCTYPE html><p>success</p>",
        )
      end

      it "can follow redirects" do
        expect(described_class.fetch_response("https://httpbin.org/redirect/2")).to match("success")
      end

      it "errors on long redirect chains" do
        expect { described_class.fetch_response("https://httpbin.org/redirect/6") }.to raise_error(
          Net::HTTPError,
          /redirect too deep/,
        )
      end
    end

    it "resolves relative redirects against the current URL" do
      stub_request(:get, "https://xkcd.com/123/info.0.json").to_return(
        status: 302,
        headers: {
          location: "next.json",
        },
      )
      stub_request(:get, "https://xkcd.com/123/next.json").to_return(
        status: 302,
        headers: {
          location: "?page=2",
        },
      )
      stub_request(:get, "https://xkcd.com/123/next.json?page=2").to_return(
        status: 200,
        body: "comic",
      )

      expect(described_class.fetch_response("https://xkcd.com/123/info.0.json")).to eq("comic")
    end

    it "resolves scheme relative redirects against the current URL" do
      stub_request(:get, "https://xkcd.com/123/info.0.json").to_return(
        status: 302,
        headers: {
          location: "//cdn.xkcd.com/123/info.0.json",
        },
      )
      stub_request(:get, "https://cdn.xkcd.com/123/info.0.json").to_return(
        status: 200,
        body: "comic",
      )

      expect(described_class.fetch_response("https://xkcd.com/123/info.0.json")).to eq("comic")
    end

    it "raises an HTTP error for a redirect without a location" do
      stub_request(:get, "https://xkcd.com/123/info.0.json").to_return(status: 302)

      expect { described_class.fetch_response("https://xkcd.com/123/info.0.json") }.to raise_error(
        Net::HTTPRetriableError,
      )
    end

    it "ignores the location of a successful response that sets cookies" do
      stub_request(:get, "https://xkcd.com/123/info.0.json").to_return(
        status: 200,
        body: "ok",
        headers: {
          "set-cookie": "a=b",
          location: "http://[::1",
        },
      )

      expect(described_class.fetch_response("https://xkcd.com/123/info.0.json")).to eq("ok")
    end

    describe "cookie handling" do
      it "forwards cookies on same-host redirects, stripping attributes" do
        stub_request(:get, "https://httpbin.org/cookies/set/a/b").to_return(
          status: 302,
          headers: {
            location: "/cookies",
            "set-cookie": ["a=b; Path=/; Secure", "c=d; HttpOnly; Max-Age=3600"],
          },
        )

        stub_request(:get, "https://httpbin.org/cookies").with(
          headers: {
            cookie: "a=b; c=d",
          },
        ).to_return(status: 200, body: "success")

        expect(described_class.fetch_response("https://httpbin.org/cookies/set/a/b")).to match(
          "success",
        )
      end

      it "does not send cookies to the wrong domain" do
        stub_request(:get, "https://httpbin.org/cookies/set/a/b").to_return(
          status: 302,
          headers: {
            location: "https://evil.com/show_cookies",
            "set-cookie": "a=b; Path=/",
          },
        )

        stub_request(:get, "https://evil.com/show_cookies").to_return(status: 200, body: "ok")

        described_class.fetch_response("https://httpbin.org/cookies/set/a/b")

        expect(WebMock).to have_requested(:get, "https://evil.com/show_cookies").with { |req|
          !req.headers.key?("Cookie")
        }
      end
    end
  end

  describe "user_agent" do
    context "with default" do
      it "has the default Discourse user agent" do
        stub_request(:get, "http://example.com/some-resource").with(
          headers: {
            "user-agent" => Discourse.user_agent,
          },
        ).to_return(status: 200, body: "test")

        described_class.fetch_response("http://example.com/some-resource")
      end
    end

    context "with custom option" do
      around do |example|
        previous_options = Onebox.options.to_h
        Onebox.options = { user_agent: "EvilTroutBot" }

        example.run

        Onebox.options = previous_options
      end

      it "has the custom user agent" do
        stub_request(:get, "http://example.com/some-resource").with(
          headers: {
            "user-agent" => "EvilTroutBot v#{Discourse::VERSION::STRING}",
          },
        ).to_return(status: 200, body: "test")

        described_class.fetch_response("http://example.com/some-resource")
      end
    end
  end

  describe ".normalize_url_for_output" do
    it do
      expect(described_class.normalize_url_for_output("http://example.com/fo o")).to eq(
        "http://example.com/fo%20o",
      )
    end

    it do
      expect(described_class.normalize_url_for_output("http://example.com/fo'o")).to eq(
        "http://example.com/fo&apos;o",
      )
    end

    it do
      expect(described_class.normalize_url_for_output('http://example.com/fo"o')).to eq(
        "http://example.com/fo&quot;o",
      )
    end

    it do
      expect(described_class.normalize_url_for_output("http://example.com/fo<o>")).to eq(
        "http://example.com/foo",
      )
    end

    it do
      expect(described_class.normalize_url_for_output("http://example.com/d’écran-à")).to eq(
        "http://example.com/d’écran-à",
      )
    end

    it do
      expect(described_class.normalize_url_for_output("//example.com/hello")).to eq(
        "//example.com/hello",
      )
    end

    it { expect(described_class.normalize_url_for_output("example.com/hello")).to eq("") }

    it do
      expect(
        described_class.normalize_url_for_output(
          "linear-gradient(310.77deg, #29AA9F 0%, #098EA6 100%)",
        ),
      ).to eq("")
    end
  end

  describe ".get_absolute_image_url" do
    it do
      expect(
        described_class.get_absolute_image_url(
          "//meta.discourse.org/favicon.ico",
          "https://meta.discourse.org",
        ),
      ).to eq("https://meta.discourse.org/favicon.ico")
    end

    it do
      expect(
        described_class.get_absolute_image_url(
          "http://meta.discourse.org/favicon.ico",
          "https://meta.discourse.org",
        ),
      ).to eq("http://meta.discourse.org/favicon.ico")
    end

    it do
      expect(
        described_class.get_absolute_image_url(
          "https://meta.discourse.org/favicon.ico",
          "https://meta.discourse.org",
        ),
      ).to eq("https://meta.discourse.org/favicon.ico")
    end

    it do
      expect(
        described_class.get_absolute_image_url("/favicon.ico", "https://meta.discourse.org"),
      ).to eq("https://meta.discourse.org/favicon.ico")
    end

    it do
      expect(
        described_class.get_absolute_image_url(
          "/favicon.ico",
          "https://meta.discourse.org/forum/subdir",
        ),
      ).to eq("https://meta.discourse.org/favicon.ico")
    end

    it do
      expect(
        described_class.get_absolute_image_url(
          "../favicon.ico",
          "https://meta.discourse.org/forum/subdir/",
        ),
      ).to eq("https://meta.discourse.org/forum/favicon.ico")
    end
  end

  describe ".uri_encode" do
    it do
      expect(described_class.uri_encode('http://example.com/f"o&o?[b"ar]')).to eq(
        "http://example.com/f%22o&o?%5Bb%22ar%5D",
      )
    end

    it do
      expect(described_class.uri_encode("http://example.com/f.o~o;?<ba'r>")).to eq(
        "http://example.com/f.o~o;?%3Cba%27r%3E",
      )
    end

    it do
      expect(described_class.uri_encode("http://example.com/<+pa'th>(foo)?b+a+r")).to eq(
        "http://example.com/%3C+pa'th%3E(foo)?b+a+r",
      )
    end

    it do
      expect(described_class.uri_encode("http://example.com/p,a:t!h-f$o@o*?b!a#r@")).to eq(
        "http://example.com/p,a:t!h-f$o@o*?b%21a#r%40",
      )
    end

    it do
      expect(described_class.uri_encode("http://example.com/path&foo?b'a<r>&qu(er)y=1")).to eq(
        "http://example.com/path&foo?b%27a%3Cr%3E&qu%28er%29y=1",
      )
    end

    it do
      expect(
        described_class.uri_encode("http://example.com/index&<script>alert('XSS');</script>"),
      ).to eq("http://example.com/index&%3Cscript%3Ealert('XSS');%3C/script%3E")
    end

    it do
      expect(
        described_class.uri_encode(
          "http://example.com/index.html?message=<script>alert('XSS');</script>",
        ),
      ).to eq(
        "http://example.com/index.html?message=%3Cscript%3Ealert%28%27XSS%27%29%3B%3C%2Fscript%3E",
      )
    end

    it do
      expect(
        described_class.uri_encode(
          "http://example.com/index.php/<IFRAME SRC=source.com onload='alert(document.cookie)'></IFRAME>",
        ),
      ).to eq(
        "http://example.com/index.php/%3CIFRAME%20SRC=source.com%20onload='alert(document.cookie)'%3E%3C/IFRAME%3E",
      )
    end

    it do
      expect(
        described_class.uri_encode("https://en.wiktionary.org/wiki/greengrocer%27s_apostrophe"),
      ).to eq("https://en.wiktionary.org/wiki/greengrocer%27s_apostrophe")
    end

    it do
      expect(
        described_class.uri_encode("https://example.com/random%2Bpath?q=random%2Bquery"),
      ).to eq("https://example.com/random%2Bpath?q=random%2Bquery")
    end

    it do
      expect(described_class.uri_encode("https://glitch.com/edit/#!/equinox-watch")).to eq(
        "https://glitch.com/edit/#!/equinox-watch",
      )
    end

    it do
      expect(
        described_class.uri_encode("https://gitpod.io/#https://github.com/eclipse-theia/theia"),
      ).to eq("https://gitpod.io/#https://github.com/eclipse-theia/theia")
    end

    it "does not encode '+' in query parameters because it is a valid way to represent a space" do
      url = "https://example.com/search?q=ruby+on+rails"
      expect(described_class.uri_encode(url)).to eq(url)
    end
  end

  describe ".normalize_dropbox_url" do
    subject(:result) { described_class.normalize_dropbox_url(url) }

    context "with non-Dropbox URL" do
      let(:url) { "https://example.com/video.mp4" }

      it "returns unchanged" do
        expect(result).to eq(url)
      end
    end

    context "with old /s/ format" do
      let(:url) { "https://www.dropbox.com/s/abc123/file.mp4" }

      it "converts to direct download domain" do
        expect(result).to eq("https://dl.dropboxusercontent.com/s/abc123/file.mp4")
      end
    end

    context "with new /scl/ format" do
      let(:url) { "https://www.dropbox.com/scl/fi/abc123/file.mp4?rlkey=xyz789&st=test" }

      it "converts to direct download domain" do
        expect(result).to include("dl.dropboxusercontent.com")
      end

      it "adds raw=1 for direct file access" do
        expect(result).to include("raw=1")
      end

      it "preserves authentication parameters" do
        expect(result).to include("rlkey=xyz789", "st=test")
      end
    end

    context "with /scl/ format without query string" do
      let(:url) { "https://www.dropbox.com/scl/fi/abc123/file.mp4" }

      it "adds raw=1 for direct file access" do
        expect(result).to include("raw=1")
      end
    end
  end
end
