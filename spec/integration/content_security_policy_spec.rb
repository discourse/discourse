# frozen_string_literal: true

RSpec.describe "content security policy integration" do
  it "adds the csp headers correctly" do
    Fabricate(:admin) # to avoid 'new installation' screen

    SiteSetting.content_security_policy = false
    get "/"
    expect(response.headers["Content-Security-Policy"]).to eq(nil)

    SiteSetting.content_security_policy = true
    get "/"
    expect(response.headers["Content-Security-Policy"]).to be_present

    expect(response.headers["Content-Security-Policy"]).to match(
      /script-src 'nonce-[^']+' 'strict-dynamic' 'wasm-unsafe-eval'; worker-src 'self' blob:;/,
    )
  end
end

RSpec.describe "sandbox content security policy" do
  def hijacked_headers(path)
    io = StringIO.new
    get path, env: { "rack.hijack" => -> { io } }
    io.string.b.split("\r\n\r\n").first.split("\r\n").drop(1)
  end

  it "serves an SVG with a sandbox policy" do
    get "/test_csp_svg"

    expect(response.status).to eq(200)
    expect(response.headers["Content-Security-Policy"]).to eq("sandbox;")
  end

  it "serves a file with a sandbox policy" do
    get "/test_csp_file"

    expect(response.status).to eq(200)
    expect(response.headers["Content-Security-Policy"]).to eq("sandbox;")
  end

  it "serves a HEAD request for a file with a sandbox policy" do
    head "/test_csp_file"

    expect(response.status).to eq(200)
    expect(response.headers["Content-Security-Policy"]).to eq("sandbox;")
  end

  it "keeps the policy a response already sets" do
    get "/test_csp_svg_with_policy"

    expect(response.headers["Content-Security-Policy"]).to eq("sandbox; img-src 'self'")
  end

  it "serves other responses without a policy" do
    get "/test_csp_text"

    expect(response.status).to eq(200)
    expect(response.headers["Content-Security-Policy"]).to be_nil
  end

  it "serves a hijacked SVG with a sandbox policy" do
    expect(hijacked_headers("/test_csp_hijacked_svg")).to include(
      "Content-Security-Policy: sandbox;",
    )
  end

  it "serves a hijacked file with a sandbox policy" do
    expect(hijacked_headers("/test_csp_hijacked_file")).to include(
      "Content-Security-Policy: sandbox;",
    )
  end
end
