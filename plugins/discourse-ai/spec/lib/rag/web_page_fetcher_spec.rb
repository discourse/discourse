# frozen_string_literal: true

RSpec.describe DiscourseAi::Rag::WebPageFetcher do
  before { enable_current_plugin }

  it "extracts readable page content and response validators" do
    url = "https://example.com/docs"
    navigation = "Home Documentation Pricing"
    article_heading = "Installation"
    article_paragraph = "Install the package."
    footer = "Privacy Terms Copyright"
    stub_request(:get, url).to_return(
      status: 200,
      headers: {
        "Content-Type" => "text/html; charset=utf-8",
        "ETag" => '"revision-2"',
        "Last-Modified" => "Wed, 19 Aug 2026 16:00:00 GMT",
      },
      body: <<~HTML,
        <html>
          <body>
            <nav>#{navigation}</nav>
            <main>
              <h1>#{article_heading}</h1>
              <p>#{article_paragraph}</p>
            </main>
            <footer>#{footer}</footer>
            <script>ignoreMe()</script>
          </body>
        </html>
      HTML
    )

    result = described_class.fetch(url: url)

    expect(result).to include(
      not_modified: false,
      url: url,
      text: "#{article_heading} #{article_paragraph}",
      etag: '"revision-2"',
      last_modified: "Wed, 19 Aug 2026 16:00:00 GMT",
    )
  end

  it "converts rectangular HTML table rows to Markdown" do
    url = "https://example.com/pricing"
    stub_request(:get, url).to_return(
      status: 200,
      headers: {
        "Content-Type" => "text/html",
      },
      body: <<~HTML,
        <main>
          <h1>Compare plans &amp; features</h1>
          <table>
            <thead>
              <tr><th colspan="5">Community</th></tr>
              <tr><th>Feature</th><th>Free</th><th>Pro</th><th>Business</th><th>Enterprise</th></tr>
            </thead>
            <tbody>
              <tr><td></td><td colspan="4">Staff seats</td></tr>
              <tr><td>Staff seats</td><td>2</td><td>5</td><td>15</td><td>Unlimited</td></tr>
              <tr><td></td><td colspan="4">Custom groups</td></tr>
              <tr>
                <td>Custom groups</td>
                <td></td>
                <td><i aria-label="Included"></i></td>
                <td><i aria-label="Included"></i></td>
                <td><i aria-label="Included"></i></td>
              </tr>
            </tbody>
          </table>
        </main>
      HTML
    )

    result = described_class.fetch(url: url)

    expect(result[:text]).to eq(<<~MARKDOWN.strip)
      Compare plans & features

      | Feature | Free | Pro | Business | Enterprise |
      | --- | --- | --- | --- | --- |
      | Staff seats | 2 | 5 | 15 | Unlimited |
      | Custom groups |  | Included | Included | Included |
    MARKDOWN
  end

  it "uses conditional request headers and handles an unchanged page" do
    url = "https://example.com/docs"
    stub_request(:get, url).to_return(status: 304)

    result =
      described_class.fetch(
        url: url,
        etag: '"revision-2"',
        last_modified: "Wed, 19 Aug 2026 16:00:00 GMT",
      )

    expect(result).to eq(not_modified: true)
    expect(
      a_request(:get, url).with(
        headers: {
          "If-None-Match" => '"revision-2"',
          "If-Modified-Since" => "Wed, 19 Aug 2026 16:00:00 GMT",
        },
      ),
    ).to have_been_made.once
  end

  it "requests and preserves Markdown content" do
    url = "https://example.com/docs.md"
    markdown = <<~MARKDOWN
      # Installation

      Run `bundle install`, then:

      - Configure the service
      - Restart the process
    MARKDOWN
    stub_request(:get, url).to_return(
      status: 200,
      headers: {
        "Content-Type" => "text/markdown; charset=utf-8",
      },
      body: markdown,
    )

    result = described_class.fetch(url: url)

    expect(result).to include(not_modified: false, url: url, text: markdown)
    expect(
      a_request(:get, url).with(headers: { "Accept" => "text/markdown, */*" }),
    ).to have_been_made.once
  end

  shared_examples "decoding a binary text response" do |content_type:|
    it "decodes UTF-8 and replaces incomplete bytes" do
      url = "https://example.com/docs"
      stub_request(:get, url).to_return(
        status: 200,
        headers: {
          "Content-Type" => "#{content_type}; charset=utf-8",
        },
        body: "Knowledge — café\nTruncated: \xE2".b,
      )

      result = described_class.fetch(url: url)

      expect(result[:text].encoding).to eq(Encoding::UTF_8)
      expect(result[:text]).to eq("Knowledge — café\nTruncated: �")
    end
  end

  context "with the text/plain content type" do
    include_examples "decoding a binary text response", content_type: "text/plain"
  end

  context "with the text/markdown content type" do
    include_examples "decoding a binary text response", content_type: "text/markdown"
  end

  it "preserves UTF-8 characters split across binary response chunks" do
    url = "https://example.com/docs"
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response["Content-Type"] = "text/markdown"
    response.stubs(:read_body).multiple_yields(["Knowledge \xE2".b], ["\x80\x94 café".b])
    http = stub
    http.stubs(:request).yields(response)
    FinalDestination::HTTP.stubs(:start).yields(http)

    result = described_class.fetch(url: url)

    expect(result[:text].encoding).to eq(Encoding::UTF_8)
    expect(result[:text]).to eq("Knowledge — café")
  end

  it "follows redirects without an additional discovery request" do
    original_url = "https://example.com/docs"
    redirected_url = "https://docs.example.com/guide"
    stub_request(:get, original_url).to_return(
      status: 302,
      headers: {
        "Location" => redirected_url,
      },
    )
    stub_request(:get, redirected_url).to_return(
      status: 200,
      headers: {
        "Content-Type" => "text/plain",
      },
      body: "The guide",
    )

    result = described_class.fetch(url: original_url)

    expect(result).to include(url: redirected_url, text: "The guide")
    expect(a_request(:get, original_url)).to have_been_made.once
    expect(a_request(:get, redirected_url)).to have_been_made.once
  end

  it "follows a relative redirect" do
    stub_request(:get, "https://example.com/docs/start").to_return(
      status: 302,
      headers: {
        "Location" => "next",
      },
    )
    stub_request(:get, "https://example.com/docs/next").to_return(
      status: 200,
      headers: {
        "Content-Type" => "text/plain",
      },
      body: "Next page",
    )

    result = described_class.fetch(url: "https://example.com/docs/start")

    expect(result).to include(url: "https://example.com/docs/next", text: "Next page")
  end

  it "rejects redirects to URLs FinalDestination rejects" do
    original_url = "https://example.com/docs"
    redirect_url = "https://example.com:8443/guide"
    stub_request(:get, original_url).to_return(status: 302, headers: { "Location" => redirect_url })
    redirect_request = stub_request(:get, redirect_url)

    expect { described_class.fetch(url: original_url) }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page URL is invalid",
    )
    expect(redirect_request).not_to have_been_requested
  end

  it "stops following redirects past the limit" do
    url = "https://example.com/docs"
    stub_request(:get, url).to_return(status: 302, headers: { "Location" => url })

    expect { described_class.fetch(url: url) }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page redirected too many times",
    )
    expect(a_request(:get, url)).to have_been_made.times(described_class::MAX_REDIRECTS + 1)
  end

  it "rejects redirects to URLs with credentials" do
    original_url = "https://example.com/docs"
    redirect_url = "https://user:secret@docs.example.com/guide"
    stub_request(:get, original_url).to_return(status: 302, headers: { "Location" => redirect_url })
    redirect_request = stub_request(:get, "https://docs.example.com/guide")

    expect { described_class.fetch(url: original_url) }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page URL is invalid",
    )
    expect(redirect_request).not_to have_been_requested
  end

  it "reports a redirect target that cannot be reached as a failed fetch" do
    stub_request(:get, "https://example.com/docs").to_return(
      status: 302,
      headers: {
        "Location" => "https://docs.example.com/guide",
      },
    )
    stub_request(:get, "https://docs.example.com/guide").to_timeout

    expect { described_class.fetch(url: "https://example.com/docs") }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page could not be fetched",
    )
  end

  it "reports a redirect without a location as its status" do
    stub_request(:get, "https://example.com/docs").to_return(status: 302)

    expect { described_class.fetch(url: "https://example.com/docs") }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page returned HTTP 302",
    )
  end

  it "reports a redirect with an empty location as its status" do
    request =
      stub_request(:get, "https://example.com/docs").to_return(
        status: 302,
        headers: {
          "Location" => "",
        },
      )

    expect { described_class.fetch(url: "https://example.com/docs") }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page returned HTTP 302",
    )
    expect(request).to have_been_requested.once
  end

  it "treats a not modified response with a location as unchanged" do
    stub_request(:get, "https://example.com/docs").to_return(
      status: 304,
      headers: {
        "Location" => "https://example.com/other",
      },
    )
    other_request = stub_request(:get, "https://example.com/other")

    expect(described_class.fetch(url: "https://example.com/docs", etag: '"revision-2"')).to eq(
      not_modified: true,
    )
    expect(other_request).not_to have_been_requested
  end

  it "reports a successful response without a body as its status" do
    stub_request(:get, "https://example.com/docs").to_return(status: 204)

    expect { described_class.fetch(url: "https://example.com/docs") }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page returned HTTP 204",
    )
  end

  it "reports an empty page as having no readable text" do
    stub_request(:get, "https://example.com/docs").to_return(status: 200, body: "")

    expect { described_class.fetch(url: "https://example.com/docs") }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page did not contain readable text",
    )
  end

  it "rejects a redirect to a URL without a host" do
    stub_request(:get, "https://example.com/docs").to_return(
      status: 302,
      headers: {
        "Location" => "///foo",
      },
    )

    expect { described_class.fetch(url: "https://example.com/docs") }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page URL is invalid",
    )
  end

  it "reports a redirect to a successful response without a body as its status" do
    stub_request(:get, "https://example.com/docs").to_return(
      status: 302,
      headers: {
        "Location" => "https://example.com/guide",
      },
    )
    stub_request(:get, "https://example.com/guide").to_return(status: 204)

    expect { described_class.fetch(url: "https://example.com/docs") }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page returned HTTP 204",
    )
  end

  it "rejects a redirect to a malformed URL" do
    stub_request(:get, "https://example.com/docs").to_return(
      status: 302,
      headers: {
        "Location" => "https://example.com/my file",
      },
    )

    expect { described_class.fetch(url: "https://example.com/docs") }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
      "The page URL is invalid",
    )
  end

  it "normalizes transport timeouts into fetch errors" do
    url = "https://example.com/docs"
    stub_request(:get, url).to_timeout

    expect { described_class.fetch(url: url) }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
    )
  end

  it "wraps a response over the size cap in a FetchError" do
    url = "https://example.com/docs"
    stub_request(:get, url).to_raise(FinalDestination::ResponseTooLarge)

    expect { described_class.fetch(url: url) }.to raise_error(
      DiscourseAi::Rag::WebPageFetcher::FetchError,
    )
  end
end
