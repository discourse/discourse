# frozen_string_literal: true

require "final_destination"

RSpec.describe FinalDestination do
  describe FinalDestination::RequestError do
    it "rescues transport failures without replacing the original exception" do
      [
        Net::ReadTimeout.new,
        Errno::ECONNREFUSED.new,
        FinalDestination::ResponseTooLarge.new,
      ].each do |failure|
        raise failure
      rescue FinalDestination::RequestError => error
        expect(error).to equal(failure)
      end
    end

    it "lets unrelated exceptions propagate" do
      expect do
        raise ArgumentError
      rescue FinalDestination::RequestError
        nil
      end.to raise_error(ArgumentError)
    end
  end

  let(:opts) do
    {
      ignore_redirects: ["https://ignore-me.com"],
      force_get_hosts: %w[https://force.get.com https://*.ihaveawildcard.com/],
      preserve_fragment_url_hosts: ["https://eviltrout.com"],
    }
  end

  let(:doc_response) { { status: 200, headers: { "Content-Type" => "text/html" } } }

  let(:image_response) { { status: 200, headers: { "Content-Type" => "image/jpeg" } } }

  let(:body_response) { { status: 200, body: "<body>test</body>" } }

  def fd_stub_request(method, url)
    stub_request(method, url).with(headers: { "Host" => URI.parse(url).hostname })
  end

  def canonical_follow(from, dest)
    fd_stub_request(:get, from).to_return(
      status: 200,
      body: "<head><link rel=\"canonical\" href=\"#{dest}\"></head>",
    )
  end

  def redirect_response(from, dest)
    fd_stub_request(:head, from).to_return(status: 302, headers: { "Location" => dest })
  end

  def fd(url)
    FinalDestination.new(url, opts)
  end

  describe ".with_url_policy" do
    it "restores the enclosing policy when a nested block raises" do
      destination = FinalDestination.new("https://example.com")

      FinalDestination.with_url_policy(->(uri) { uri.hostname != "example.com" }) do
        expect do
          FinalDestination.with_url_policy(->(uri) { uri.hostname == "example.com" }) do
            expect(destination.validate_uri).to eq(true)
            raise ArgumentError, "failed fetch"
          end
        end.to raise_error(ArgumentError, "failed fetch")

        expect(destination.validate_uri).to eq(false)
      end

      expect(destination.validate_uri).to eq(true)
    end

    it "blocks a fetch denied by the policy even for allowed_origins" do
      url = "https://mirror.internal:8443/file.tar.gz"
      destination = FinalDestination.new(url, allowed_origins: [url])
      fd_stub_request(:get, url).to_return(status: 200, body: "ok")

      FinalDestination.with_url_policy(->(uri) { uri.hostname != "mirror.internal" }) do
        expect(destination.validate_uri).to eq(false)
        expect(destination.get { |_response, _chunk, _uri| }).to be_nil
      end

      expect(a_request(:get, /file\.tar\.gz/)).not_to have_been_made
    end
  end

  it "correctly parses ignored hostnames" do
    fd =
      FinalDestination.new(
        "https://meta.discourse.org",
        ignore_redirects: %w[http://google.com youtube.com https://meta.discourse.org ://bing.com],
      )

    expect(fd.ignored).to eq(
      [
        { hostname: "test.localhost", path: "" },
        { hostname: "google.com", path: "" },
        { hostname: "meta.discourse.org", path: "" },
      ],
    )
  end

  it "does not ignore URLs on the same domain but outside subfolder path" do
    set_subfolder "/forum"

    fd =
      FinalDestination.new(
        "https://test.localhost/blog/article",
        ignore_redirects: ["https://test.localhost/forum"],
      )

    expect(fd.ignored).to include({ hostname: "test.localhost", path: "/forum" })

    fd_stub_request(:head, "https://test.localhost/blog/article").to_return(
      status: 200,
      headers: {
        "Content-Type" => "text/html",
      },
    )

    result = fd.resolve
    expect(result.to_s).to eq("https://test.localhost/blog/article")
    expect(fd.status).to eq(:resolved)
  end

  it "still performs SSRF checks for URLs on same domain but outside subfolder" do
    set_subfolder "/forum"
    WebMock.enable!(except: [:final_destination])

    FinalDestination::SSRFDetector
      .stubs(:lookup_and_filter_ips)
      .with("test.localhost", anything)
      .raises(FinalDestination::SSRFDetector::DisallowedIpError)

    fd =
      FinalDestination.new(
        "https://test.localhost/blog/article",
        ignore_redirects: ["https://test.localhost/forum"],
      )

    result = fd.resolve
    expect(result).to be_nil
    expect(fd.status).to eq(:invalid_address)
  ensure
    WebMock.enable!
  end

  it "includes the base_url in ignored hostnames by default" do
    fd = FinalDestination.new("https://meta.discourse.org")
    uri = URI.parse(Discourse.base_url)
    expect(fd.ignored).to eq([{ hostname: uri.hostname, path: uri.path }])
  end

  it "raises an error when URL is too long to encode" do
    expect {
      FinalDestination.new("https://meta.discourse.org/" + "x" * UrlHelper::MAX_URL_LENGTH)
    }.to raise_error(FinalDestination::UrlEncodingError)
  end

  describe ".resolve" do
    context "with real HTTP connection setup" do
      before { WebMock.enable!(except: [:final_destination]) }
      after { WebMock.enable! }

      it "uses one address lookup and stops before connecting if it consumes the deadline" do
        FinalDestination::SSRFDetector
          .expects(:lookup_and_filter_ips)
          .with do |host, timeout:, **|
            sleep 0.1
            host == "eviltrout.com" && timeout <= 0.05
          end
          .returns(["1.2.3.4"])
        TCPSocket.expects(:open).never

        expect(FinalDestination.resolve("https://eviltrout.com", total_timeout: 0.05)).to be_nil
      end

      it "returns nil for an unresolvable URL" do
        FinalDestination::SSRFDetector.stubs(:lookup_ips).raises(SocketError)
        expect(fd("https://example.com").resolve).to be_nil
      end

      it "reports a DNS timeout as an invalid address" do
        FinalDestination::SSRFDetector.stubs(:lookup_ips).raises(Timeout::Error)
        final = fd("https://example.com")
        expect(final.resolve).to be_nil
        expect(final.status).to eq(:invalid_address)
      end
    end

    it "has a ready status code before anything happens" do
      expect(fd("https://eviltrout.com").status).to eq(:ready)
    end

    it "returns nil for an invalid url" do
      expect(fd(nil).resolve).to be_nil
      expect(fd("asdf").resolve).to be_nil
    end

    it "applies max_body_bytes to each request" do
      final = FinalDestination.new("https://eviltrout.com", opts.merge(max_body_bytes: 4))
      FinalDestination::HTTP
        .expects(:start)
        .with(anything, anything, has_entry(max_body_bytes: 4))
        .returns(Net::HTTPOK.new("1.1", "200", "OK"))

      final.resolve
    end

    it "returns nil when the body ends before its Content-Length" do
      final = FinalDestination.new("https://eviltrout.com", opts.merge(follow_canonical: true))
      FinalDestination::HTTP.expects(:start).raises(EOFError)

      expect(final.resolve).to be_nil
      expect(final.status).to eq(:failure)
    end

    it "returns nil when read timeouts" do
      fd_stub_request(:head, "https://discourse.org").to_raise(Net::ReadTimeout)

      expect(fd("https://discourse.org").resolve).to eq(nil)
    end

    context "without redirects" do
      before { fd_stub_request(:head, "https://eviltrout.com/").to_return(doc_response) }

      it "returns the final url" do
        final = FinalDestination.new("https://eviltrout.com", opts)
        expect(final.resolve.to_s).to eq("https://eviltrout.com")
        expect(final.redirected?).to eq(false)
        expect(final.status).to eq(:resolved)
      end
    end

    it "ignores redirects" do
      final = FinalDestination.new("https://ignore-me.com/some-url", opts)
      expect(final.resolve.to_s).to eq("https://ignore-me.com/some-url")
      expect(final.redirected?).to eq(false)
      expect(final.status).to eq(:resolved)
    end

    it "does not ignore redirects when hostname does not properly match forum hostname" do
      invalid_ignore_url = Discourse.base_url_no_prefix + ".baddude.com.au/some-url"
      fd_stub_request(:head, invalid_ignore_url).to_return(doc_response)
      final = FinalDestination.new(invalid_ignore_url, opts)
      expect(final.resolve.to_s).to eq(invalid_ignore_url)
      expect(WebMock).to have_requested(:head, invalid_ignore_url)
      expect(final.redirected?).to eq(false)
      expect(final.status).to eq(:resolved)
    end

    it "does not ignore redirects when hostname contains forum hostname as prefix" do
      base_hostname = URI.parse(Discourse.base_url_no_prefix).hostname
      invalid_ignore_url = "https://attacker-#{base_hostname}/some-url"
      fd_stub_request(:head, invalid_ignore_url).to_return(doc_response)
      final = FinalDestination.new(invalid_ignore_url, opts)
      expect(final.resolve.to_s).to eq(invalid_ignore_url)
      expect(WebMock).to have_requested(:head, invalid_ignore_url)
      expect(final.redirected?).to eq(false)
      expect(final.status).to eq(:resolved)
    end

    it "does not ignore redirects when dots in hostname are replaced with other characters" do
      base_hostname = URI.parse(Discourse.base_url_no_prefix).hostname
      mangled_hostname = base_hostname.gsub(".", "-")
      invalid_ignore_url = "https://#{mangled_hostname}.attacker.com/some-url"
      fd_stub_request(:head, invalid_ignore_url).to_return(doc_response)
      final = FinalDestination.new(invalid_ignore_url, opts)
      expect(final.resolve.to_s).to eq(invalid_ignore_url)
      expect(WebMock).to have_requested(:head, invalid_ignore_url)
      expect(final.redirected?).to eq(false)
      expect(final.status).to eq(:resolved)
    end

    context "with underscores in URLs" do
      before { fd_stub_request(:head, "https://some_thing.example.com").to_return(doc_response) }

      it "doesn't raise errors with underscores in urls" do
        final = FinalDestination.new("https://some_thing.example.com", opts)
        expect(final.resolve.to_s).to eq("https://some_thing.example.com")
        expect(final.redirected?).to eq(false)
        expect(final.status).to eq(:resolved)
      end
    end

    context "with a couple of redirects" do
      before do
        redirect_response("https://eviltrout.com", "https://codinghorror.com/blog")
        redirect_response("https://codinghorror.com/blog", "https://discourse.org")
        fd_stub_request(:head, "https://discourse.org").to_return(doc_response)
      end

      it "returns the final url" do
        final = FinalDestination.new("https://eviltrout.com", opts)
        expect(final.resolve.to_s).to eq("https://discourse.org")
        expect(final.redirected?).to eq(true)
        expect(final.status).to eq(:resolved)
      end
    end

    it "resolves a relative redirect against the current URL" do
      redirect_response("https://eviltrout.com/docs/start", "next?page=2")
      fd_stub_request(:head, "https://eviltrout.com/docs/next?page=2").to_return(doc_response)

      expect(fd("https://eviltrout.com/docs/start").resolve.to_s).to eq(
        "https://eviltrout.com/docs/next?page=2",
      )
    end

    it "rejects a redirect to a malformed location" do
      redirect_response("https://eviltrout.com/docs", "/my file")

      final = fd("https://eviltrout.com/docs")

      expect(final.resolve).to be_nil
      expect(final.status).to eq(:invalid_address)
      expect(final.hostname).to be_nil
    end

    it "does not follow an empty redirect location" do
      request = redirect_response("https://eviltrout.com/docs", "")

      expect(fd("https://eviltrout.com/docs").resolve).to be_nil
      expect(request).to have_been_requested.once
    end

    context "with too many redirects" do
      before do
        redirect_response("https://eviltrout.com", "https://codinghorror.com/blog")
        redirect_response("https://codinghorror.com/blog", "https://discourse.org")
        fd_stub_request(:head, "https://discourse.org").to_return(doc_response)
      end

      it "returns the final url" do
        final = FinalDestination.new("https://eviltrout.com", opts.merge(max_redirects: 1))
        expect(final.resolve).to be_nil
        expect(final.redirected?).to eq(true)
        expect(final.status).to eq(:too_many_redirects)
      end
    end

    context "with a redirect to an internal IP" do
      before do
        redirect_response("https://eviltrout.com", "https://private-host.com")
        fd_stub_request(:head, "https://private-host.com").to_raise(
          FinalDestination::SSRFDetector::DisallowedIpError,
        )
      end

      it "reports an invalid address" do
        final = FinalDestination.new("https://eviltrout.com", opts)
        expect(final.resolve).to be_nil
        expect(final.redirected?).to eq(true)
        expect(final.status).to eq(:invalid_address)
      end
    end

    context "with a redirect to login path" do
      before { redirect_response("https://eviltrout.com/t/xyz/1", "https://eviltrout.com/login") }

      it "does not follow redirect" do
        final = FinalDestination.new("https://eviltrout.com/t/xyz/1", opts)
        expect(final.resolve.to_s).to eq("https://eviltrout.com/t/xyz/1")
        expect(final.redirected?).to eq(false)
        expect(final.status).to eq(:resolved)
      end
    end

    context "when following canonical links" do
      it "resolves the canonical link as the final destination" do
        canonical_follow("https://eviltrout.com", "https://codinghorror.com/blog")
        fd_stub_request(:head, "https://codinghorror.com/blog").to_return(doc_response)

        final = FinalDestination.new("https://eviltrout.com", opts.merge(follow_canonical: true))

        expect(final.resolve.to_s).to eq("https://codinghorror.com/blog")
        expect(final.redirected?).to eq(false)
        expect(final.status).to eq(:resolved)
      end

      it "resolves the canonical link when the URL is relative" do
        host = "https://codinghorror.com"

        canonical_follow("#{host}/blog", "/blog/canonical")
        fd_stub_request(:head, "#{host}/blog/canonical").to_return(doc_response)

        final = FinalDestination.new("#{host}/blog", opts.merge(follow_canonical: true))

        expect(final.resolve.to_s).to eq("#{host}/blog/canonical")
        expect(final.redirected?).to eq(false)
        expect(final.status).to eq(:resolved)
      end

      it "resolves the canonical link when the URL is relative and does not start with the / symbol" do
        host = "https://codinghorror.com"
        canonical_follow("#{host}/blog", "blog/canonical")
        fd_stub_request(:head, "#{host}/blog/canonical").to_return(doc_response)

        final = FinalDestination.new("#{host}/blog", opts.merge(follow_canonical: true))

        expect(final.resolve.to_s).to eq("#{host}/blog/canonical")
        expect(final.redirected?).to eq(false)
        expect(final.status).to eq(:resolved)
      end

      it "does not follow the canonical link if it's the same as the current URL" do
        canonical_follow("https://eviltrout.com", "https://eviltrout.com")

        final = FinalDestination.new("https://eviltrout.com", opts.merge(follow_canonical: true))

        expect(final.resolve.to_s).to eq("https://eviltrout.com")
        expect(final.redirected?).to eq(false)
        expect(final.status).to eq(:resolved)
      end

      it "does not follow the canonical link if it's invalid" do
        canonical_follow("https://eviltrout.com", "")

        final = FinalDestination.new("https://eviltrout.com", opts.merge(follow_canonical: true))

        expect(final.resolve.to_s).to eq("https://eviltrout.com")
        expect(final.redirected?).to eq(false)
        expect(final.status).to eq(:resolved)
      end
    end

    context "when forcing GET" do
      it "uses GET when forced" do
        url = "https://force.get.com/posts?page=4"
        get_stub = fd_stub_request(:get, url)
        head_stub = fd_stub_request(:head, url)

        final = FinalDestination.new(url, opts)
        expect(final.resolve.to_s).to eq(url)
        expect(final.status).to eq(:resolved)
        expect(get_stub).to have_been_requested
        expect(head_stub).to_not have_been_requested
      end

      it "uses HEAD when GET is not forced" do
        url = "https://eviltrout.com/posts?page=2"
        get_stub = fd_stub_request(:get, url)
        head_stub = fd_stub_request(:head, url)

        final = FinalDestination.new(url, opts)
        expect(final.resolve.to_s).to eq(url)
        expect(final.status).to eq(:resolved)
        expect(get_stub).to_not have_been_requested
        expect(head_stub).to have_been_requested
      end

      it "uses GET for a matching wildcard subdomain" do
        url = "https://any-subdomain.ihaveawildcard.com/some/other/content"
        get_stub = fd_stub_request(:get, url)
        head_stub = fd_stub_request(:head, url)

        final = FinalDestination.new(url, opts)
        expect(final.resolve.to_s).to eq(url)
        expect(final.status).to eq(:resolved)
        expect(get_stub).to have_been_requested
        expect(head_stub).to_not have_been_requested
      end

      it "uses HEAD for subdomains when the forced GET domain has no wildcard" do
        url = "https://particularly.eviltrout.com/has/a/secret/plan"
        get_stub = fd_stub_request(:get, url)
        head_stub = fd_stub_request(:head, url)

        final = FinalDestination.new(url, opts)
        expect(final.resolve.to_s).to eq(url)
        expect(final.status).to eq(:resolved)
        expect(get_stub).to_not have_been_requested
        expect(head_stub).to have_been_requested
      end
    end

    context "when HEAD not supported" do
      before do
        fd_stub_request(:get, "https://eviltrout.com").to_return(
          status: 301,
          headers: {
            "Location" => "https://discourse.org",
            "Set-Cookie" => "evil=trout",
          },
        )
        fd_stub_request(:head, "https://discourse.org")
      end

      context "when the status code is 405" do
        before { fd_stub_request(:head, "https://eviltrout.com").to_return(status: 405) }

        it "tries a GET" do
          final = FinalDestination.new("https://eviltrout.com", opts)
          expect(final.resolve.to_s).to eq("https://discourse.org")
          expect(final.status).to eq(:resolved)
          expect(final.cookie).to eq("evil=trout")
        end
      end

      context "when the status code is 501" do
        before { fd_stub_request(:head, "https://eviltrout.com").to_return(status: 501) }

        it "tries a GET" do
          final = FinalDestination.new("https://eviltrout.com", opts)
          expect(final.resolve.to_s).to eq("https://discourse.org")
          expect(final.status).to eq(:resolved)
          expect(final.cookie).to eq("evil=trout")
        end
      end

      it "correctly extracts cookies during GET" do
        fd_stub_request(:head, "https://eviltrout.com").to_return(status: 405)

        fd_stub_request(:get, "https://eviltrout.com").to_return(
          status: 302,
          body: "",
          headers: {
            "Location" => "https://eviltrout.com",
            "Set-Cookie" => [
              "foo=219ffwef9w0f; expires=Mon, 19-Feb-2018 10:44:24 GMT; path=/; domain=eviltrout.com",
              "bar=1",
              "baz=2; expires=Tue, 19-Feb-2019 10:14:24 GMT; path=/; domain=eviltrout.com",
            ],
          },
        )

        fd_stub_request(:head, "https://eviltrout.com").with(
          headers: {
            "Cookie" => "foo=219ffwef9w0f; bar=1; baz=2",
          },
        )

        final = FinalDestination.new("https://eviltrout.com", opts)
        expect(final.resolve.to_s).to eq("https://eviltrout.com")
        expect(final.status).to eq(:resolved)
        expect(final.cookie).to eq("foo=219ffwef9w0f; bar=1; baz=2")
      end
    end

    it "formats a single cookie correctly" do
      fd_stub_request(:head, "https://eviltrout.com").to_return(
        status: 302,
        headers: {
          "Location" => "https://eviltrout.com",
          "Set-Cookie" =>
            "foo=219ffwef9w0f; expires=Mon, 19-Feb-2018 10:44:24 GMT; path=/; domain=eviltrout.com",
        },
      )

      fd_stub_request(:head, "https://eviltrout.com").with(
        headers: {
          "Cookie" => "foo=219ffwef9w0f",
        },
      )

      final = FinalDestination.new("https://eviltrout.com", opts)
      expect(final.resolve.to_s).to eq("https://eviltrout.com")
      expect(final.status).to eq(:resolved)
      expect(final.cookie).to eq("foo=219ffwef9w0f")
    end

    it "formats multiple cookies correctly" do
      fd_stub_request(:head, "https://eviltrout.com").to_return(
        status: 302,
        headers: {
          "Location" => "https://eviltrout.com",
          "Set-Cookie" => [
            "foo=219ffwef9w0f; expires=Mon, 19-Feb-2018 10:44:24 GMT; path=/; domain=eviltrout.com",
            "bar=1",
            "baz=2; expires=Tue, 19-Feb-2019 10:14:24 GMT; path=/; domain=eviltrout.com",
          ],
        },
      )

      fd_stub_request(:head, "https://eviltrout.com").with(
        headers: {
          "Cookie" => "foo=219ffwef9w0f; bar=1; baz=2",
        },
      )

      final = FinalDestination.new("https://eviltrout.com", opts)
      expect(final.resolve.to_s).to eq("https://eviltrout.com")
      expect(final.status).to eq(:resolved)
      expect(final.cookie).to eq("foo=219ffwef9w0f; bar=1; baz=2")
    end

    it "persists fragment url" do
      origin_url = "https://eviltrout.com/origin/lib/code/foobar.rb"
      upstream_url = "https://eviltrout.com/upstream/lib/code/foobar.rb"

      redirect_response(origin_url, upstream_url)
      fd_stub_request(:head, upstream_url).to_return(doc_response)

      final = FinalDestination.new("#{origin_url}#L154-L205", opts)
      expect(final.resolve.to_s).to eq("#{upstream_url}#L154-L205")
      expect(final.status).to eq(:resolved)
    end

    context "with content_type" do
      before do
        fd_stub_request(:head, "https://eviltrout.com/this/is/an/image").to_return(image_response)
      end

      it "returns a content_type" do
        final = FinalDestination.new("https://eviltrout.com/this/is/an/image", opts)
        expect(final.resolve.to_s).to eq("https://eviltrout.com/this/is/an/image")
        expect(final.content_type).to eq("image/jpeg")
        expect(final.status).to eq(:resolved)
      end
    end

    context "when the response is a bot verification challenge" do
      it "detects a WAF challenge header" do
        fd_stub_request(:head, "https://eviltrout.com").to_return(
          status: 202,
          headers: {
            "x-amzn-waf-action" => "challenge",
          },
        )

        final = FinalDestination.new("https://eviltrout.com", opts)
        expect(final.resolve).to be_nil
        expect(final.status).to eq(:failure)
        expect(final.status_code).to eq(202)
        expect(final.bot_challenge?).to eq(true)
      end

      it "detects a CDN challenge header" do
        fd_stub_request(:head, "https://eviltrout.com").to_return(
          status: 403,
          headers: {
            "cf-mitigated" => "challenge",
          },
        )

        final = FinalDestination.new("https://eviltrout.com", opts)
        expect(final.resolve).to be_nil
        expect(final.status).to eq(:failure)
        expect(final.status_code).to eq(403)
        expect(final.bot_challenge?).to eq(true)
      end

      it "does not report a challenge for a plain error response" do
        fd_stub_request(:head, "https://eviltrout.com").to_return(status: 403)

        final = FinalDestination.new("https://eviltrout.com", opts)
        expect(final.resolve).to be_nil
        expect(final.status).to eq(:failure)
        expect(final.status_code).to eq(403)
        expect(final.bot_challenge?).to eq(false)
      end
    end
  end

  describe "#get" do
    let(:fd) { FinalDestination.new("http://wikipedia.com", opts.merge(verbose: true)) }

    before { described_class.clear_https_cache!("wikipedia.com") }

    context "when there is a redirect" do
      after { WebMock.reset! }

      it "follows a relative redirect against the current URL" do
        stub_request(:get, "https://wikipedia.com/docs/start").to_return(
          status: 302,
          headers: {
            "location" => "?page=2",
          },
        )
        stub_request(:get, "https://wikipedia.com/docs/start?page=2").to_return(
          status: 200,
          body: "ok",
        )

        body = +""
        result =
          FinalDestination.new("https://wikipedia.com/docs/start").get { |_, c| body << c.to_s }

        expect(result).to eq("https://wikipedia.com/docs/start?page=2")
        expect(body).to eq("ok")
      end

      it "does not follow an empty redirect location" do
        request =
          stub_request(:get, "https://wikipedia.com/docs").to_return(
            status: 302,
            headers: {
              "location" => "",
            },
          )

        expect(FinalDestination.new("https://wikipedia.com/docs").get {}).to be_nil
        expect(request).to have_been_requested.once
      end

      it "does not follow a redirect to a URL without a host" do
        stub_request(:get, "https://wikipedia.com/docs").to_return(
          status: 302,
          headers: {
            "location" => "///foo",
          },
        )

        expect(FinalDestination.new("https://wikipedia.com/docs").get {}).to be_nil
      end

      it "records the status code of the final response" do
        stub_request(:get, "https://wikipedia.com/docs").to_return(status: 204)
        destination = FinalDestination.new("https://wikipedia.com/docs")

        destination.get {}

        expect(destination.status_code).to eq(204)
      end

      it "does not follow the location of a not modified response" do
        stub_request(:get, "https://wikipedia.com/docs").to_return(
          status: 304,
          headers: {
            "location" => "https://wikipedia.com/other",
          },
        )
        other_request = stub_request(:get, "https://wikipedia.com/other")
        statuses = []

        FinalDestination.new("https://wikipedia.com/docs").get { |resp| statuses << resp.code }

        expect(statuses).to eq(["304"])
        expect(other_request).not_to have_been_requested
      end

      it "does not forward 'Authorization' header to subsequent hosts" do
        fd =
          FinalDestination.new(
            "http://wikipedia.com",
            headers: {
              "Authorization" => "Basic #{Base64.strict_encode64("account_id:license_key")}",
            },
          )

        stub_request(:get, "http://wikipedia.com").with(
          basic_auth: %w[account_id license_key],
        ).to_return(status: 302, body: "", headers: { "Location" => "http://some.host.com/" })

        stub_request(:get, "http://some.host.com/")
          .with { |req| expect(req.headers.key?("Authorization")).to eq(false) }
          .to_return(status: 200, body: "")

        fd.get {}
      end
    end

    context "when there is a timeout" do
      subject(:get) { fd.get {} }

      before { fd.stubs(:safe_session).raises(Timeout::Error) }

      it "logs the exception" do
        Rails
          .logger
          .expects(:warn)
          .with(regexp_matches(/FinalDestination could not resolve URL \(timeout\)/))
        get
      end

      it "returns nothing" do
        expect(get).to be_blank
      end
    end

    context "with timeouts" do
      let(:fd) do
        FinalDestination.new(
          "http://wikipedia.com",
          opts.merge(read_timeout: 30, total_timeout: 60),
        )
      end

      it "applies them to the connection" do
        FinalDestination::HTTP.expects(:start).with(
          "wikipedia.com",
          80,
          has_entries(read_timeout: 30, total_timeout: 60),
        )

        fd.get {}
      end
    end

    context "when there is an SSL error" do
      subject(:get) { fd.get {} }

      before { fd.stubs(:safe_session).raises(OpenSSL::SSL::SSLError) }

      it "logs the exception" do
        Rails.logger.expects(:warn).with(regexp_matches(/an error with ssl occurred/i))
        get
      end

      it "returns nothing" do
        expect(get).to be_blank
      end
    end
  end

  describe ".validate_url_format" do
    it "supports http urls" do
      expect(fd("http://eviltrout.com").validate_uri_format).to eq(true)
    end

    it "supports https urls" do
      expect(fd("https://eviltrout.com").validate_uri_format).to eq(true)
    end

    it "doesn't support ftp urls" do
      expect(fd("ftp://eviltrout.com").validate_uri_format).to eq(false)
    end

    it "doesn't support IP urls" do
      expect(fd("http://104.25.152.10").validate_uri_format).to eq(false)
      expect(fd("https://[2001:abc:de:01:0:3f0:6a65:c2bf]").validate_uri_format).to eq(false)
    end

    it "returns false for schemeless URL" do
      expect(fd("eviltrout.com").validate_uri_format).to eq(false)
    end

    it "returns false for nil URL" do
      expect(fd(nil).validate_uri_format).to eq(false)
    end

    it "returns false for invalid https ports" do
      expect(fd("https://eviltrout.com:8000").validate_uri_format).to eq(false)
    end

    it "returns true for valid http and https ports" do
      expect(fd("http://eviltrout.com:80").validate_uri_format).to eq(true)
      expect(fd("https://eviltrout.com:443").validate_uri_format).to eq(true)
    end

    it "returns false for invalid http port" do
      expect(fd("http://eviltrout.com:21").validate_uri_format).to eq(false)
    end

    context "when s3_endpoint defined" do
      before { SiteSetting.s3_endpoint = "http://minio.local:9000" }

      it "returns false if the host is not in allowed_internal_hosts" do
        expect(fd("http://discoursetest.minio.local:9000").validate_uri_format).to eq(false)
      end

      it "returns true if the host is in allowed_internal_hosts" do
        GlobalSetting.stubs(:allowed_internal_hosts).returns(
          %w[minio.local discoursetest.minio.local].join("|"),
        )
        expect(fd("http://discoursetest.minio.local:9000").validate_uri_format).to eq(true)
      end
    end
  end

  describe "#validate_uri" do
    it "raises ArgumentError when the removed validate_uri option is passed" do
      expect { FinalDestination.new("https://example.com", validate_uri: false) }.to raise_error(
        ArgumentError,
      )
      expect { FinalDestination.new("https://example.com", validate_uri: true) }.to raise_error(
        ArgumentError,
      )
    end

    it "raises ArgumentError for invalid allowed_origins entries" do
      [
        "ftp://example.com",
        "example.com",
        "",
        "https://mirror.example.org:invalid/path",
        "http://[invalid",
        "https://example.com:0/path",
        "https://example.com:99999/path",
      ].each do |invalid_origin|
        expect {
          FinalDestination.new("https://example.com", allowed_origins: [invalid_origin])
        }.to raise_error(ArgumentError)
      end

      expect { FinalDestination.new("https://example.com", allowed_origins: "") }.to raise_error(
        ArgumentError,
      )
    end

    it "allows matching scheme, hostname, and port in allowed_origins including IP literals" do
      allowed = [
        "https://mirror.internal:8443/prefix",
        "http://10.0.0.5:9000",
        "http://[::1]:8443",
        URI::Generic.build(scheme: "https", host: "10.0.0.6"),
      ]

      expect(
        FinalDestination.new(
          "https://MIRROR.INTERNAL:8443/other/file.tar.gz",
          allowed_origins: allowed,
        ).validate_uri,
      ).to eq(true)
      expect(
        FinalDestination.new(
          "http://10.0.0.5:9000/backup.tar.gz",
          allowed_origins: allowed,
        ).validate_uri,
      ).to eq(true)
      expect(
        FinalDestination.new(
          "http://[::1]:8443/backup.tar.gz",
          allowed_origins: allowed,
        ).validate_uri,
      ).to eq(true)
      expect(
        FinalDestination.new(
          "https://10.0.0.6/backup.tar.gz",
          allowed_origins: allowed,
        ).validate_uri,
      ).to eq(true)
    end

    it "rejects URLs whose scheme, hostname, or port differs from allowed_origins" do
      allowed = %w[https://mirror.internal:8443/prefix http://10.0.0.5:9000]

      expect(
        FinalDestination.new(
          "http://mirror.internal:8443/file.tar.gz",
          allowed_origins: allowed,
        ).validate_uri,
      ).to eq(false)
      expect(
        FinalDestination.new(
          "https://mirror.internal:9200/file.tar.gz",
          allowed_origins: allowed,
        ).validate_uri,
      ).to eq(false)
      expect(
        FinalDestination.new(
          "https://other.internal:8443/file.tar.gz",
          allowed_origins: allowed,
        ).validate_uri,
      ).to eq(false)
      expect(
        FinalDestination.new(
          "https://10.0.0.5/backup.tar.gz",
          allowed_origins: allowed,
        ).validate_uri,
      ).to eq(false)
    end

    it "allows upgrading an HTTP port 80 allowed origin to HTTPS port 443 on the same host" do
      expect(
        FinalDestination.new(
          "https://10.0.0.5/backup.tar.gz",
          allowed_origins: ["http://10.0.0.5/backup.tar.gz"],
        ).validate_uri,
      ).to eq(true)
      expect(
        FinalDestination.new(
          "http://10.0.0.5/backup.tar.gz",
          allowed_origins: ["https://10.0.0.5/backup.tar.gz"],
        ).validate_uri,
      ).to eq(false)
    end

    it "blocks redirects from an allowed origin to an unapproved port and logs when verbose" do
      fake_logger = FakeLogger.new
      Rails.logger.broadcast_to(fake_logger)
      GlobalSetting.stubs(:allowed_internal_hosts).returns("mirror.internal")
      from = "https://mirror.internal:8443/file.tar.gz"
      to = "http://mirror.internal:9200/admin"
      fd_stub_request(:get, from).to_return(status: 302, headers: { "Location" => to })
      fd_stub_request(:get, to).to_return(status: 200, body: "secret")

      destination = FinalDestination.new(from, allowed_origins: [from], verbose: true)

      expect(destination.get { |_response, _chunk, _uri| }).to be_nil
      expect(a_request(:get, from)).to have_been_made.once
      expect(a_request(:get, /admin/)).not_to have_been_made
      expect(fake_logger.warnings).to include(
        match(/FinalDestination could not get URL \(invalid URI\): #{Regexp.escape(to)}/),
      )
    ensure
      Rails.logger.stop_broadcasting_to(fake_logger)
    end
  end

  describe "https cache" do
    it "caches HTTPS lookups" do
      FinalDestination.clear_https_cache!("wikipedia.com")

      fd_stub_request(:head, "http://wikipedia.com/image.png").to_return(
        status: 302,
        body: "",
        headers: {
          location: "https://wikipedia.com/image.png",
        },
      )

      fd_stub_request(:head, "https://wikipedia.com/image.png")

      fd("http://wikipedia.com/image.png").resolve

      fd_stub_request(:head, "https://wikipedia.com/image2.png")

      fd("http://wikipedia.com/image2.png").resolve
    end

    it "does not cache HTTPS lookups across different hosts in #resolve" do
      fd_stub_request(:head, "http://eviltrout.com/image.png").to_return(
        status: 302,
        body: "",
        headers: {
          location: "https://wikipedia.com/image.png",
        },
      )
      fd_stub_request(:head, "https://wikipedia.com/image.png")
      http_request = fd_stub_request(:head, "http://wikipedia.com/image2.png")

      expect(fd("http://eviltrout.com/image.png").resolve.to_s).to eq(
        "https://wikipedia.com/image.png",
      )
      expect(FinalDestination.is_https_domain?("wikipedia.com")).to eq(false)
      expect(fd("http://wikipedia.com/image2.png").resolve.to_s).to eq(
        "http://wikipedia.com/image2.png",
      )
      expect(http_request).to have_been_requested
    end

    it "does not cache HTTPS lookups across different hosts in #get" do
      fd_stub_request(:get, "http://eviltrout.com/image.png").to_return(
        status: 302,
        body: "",
        headers: {
          location: "https://wikipedia.com/image.png",
        },
      )
      fd_stub_request(:get, "https://wikipedia.com/image.png").to_return(status: 200, body: "ok")
      http_request =
        fd_stub_request(:get, "http://wikipedia.com/image2.png").to_return(
          status: 200,
          body: "http",
        )

      expect(fd("http://eviltrout.com/image.png").get {}).to eq("https://wikipedia.com/image.png")
      expect(FinalDestination.is_https_domain?("wikipedia.com")).to eq(false)
      expect(fd("http://wikipedia.com/image2.png").get {}).to eq("http://wikipedia.com/image2.png")
      expect(http_request).to have_been_requested
    end
  end

  describe "#normalized_url" do
    it "correctly normalizes url" do
      fragment_url =
        "https://eviltrout.com/2016/02/25/fixing-android-performance.html#discourse-comments"

      expect(fd(fragment_url).normalized_url.to_s).to eq(fragment_url)

      expect(fd("https://eviltrout.com?s=180&#038;d=mm&#038;r=g").normalized_url.to_s).to eq(
        "https://eviltrout.com?s=180&#038;d=mm&%23038;r=g",
      )

      expect(fd("http://example.com/?a=\11\15").normalized_url.to_s).to eq(
        "http://example.com/?a=%09%0D",
      )

      expect(
        fd("https://ru.wikipedia.org/wiki/%D0%A1%D0%B2%D0%BE%D0%B1%D0%BE").normalized_url.to_s,
      ).to eq("https://ru.wikipedia.org/wiki/%D0%A1%D0%B2%D0%BE%D0%B1%D0%BE")

      expect(fd("https://ru.wikipedia.org/wiki/Свобо").normalized_url.to_s).to eq(
        "https://ru.wikipedia.org/wiki/%D0%A1%D0%B2%D0%BE%D0%B1%D0%BE",
      )
    end
  end
end
