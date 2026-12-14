# frozen_string_literal: true

RSpec.describe Middleware::RequestLimits do
  let(:downstream_captures) { [] }
  let(:app) do
    captures = downstream_captures
    lambda do |env|
      body = env["rack.input"]&.read
      captures << {
        input_class: env["rack.input"].class,
        content_length: env["CONTENT_LENGTH"],
        body_bytesize: body&.bytesize,
      }
      [200, { "Content-Type" => "text/plain" }, ["ok"]]
    end
  end
  let(:middleware) { described_class.new(app) }

  after { described_class.reset_custom_large_body_routes! }

  it "logs rejection reason, method, observed count, and limit without logging sensitive contents" do
    logged_messages = []
    Rails.logger.stubs(:warn).with { |msg| logged_messages << msg }

    secret_path = "/secret-path-token-#{"a" * 4100}"
    status, = middleware.call(Rack::MockRequest.env_for(secret_path, method: "GET"))

    expect(status).to eq(414)
    expect(logged_messages.last).to include("reason=path_too_long", "method=GET", "limit=4096")
    expect(logged_messages.last).not_to include("secret-path-token")

    secret_query = "token=super-secret-value-#{"q" * 33_000}"
    status, = middleware.call(Rack::MockRequest.env_for("/latest?#{secret_query}", method: "GET"))

    expect(status).to eq(414)
    expect(logged_messages.last).to include("reason=query_too_long", "method=GET", "limit=32768")
    expect(logged_messages.last).not_to include("super-secret-value")

    secret_body = "super-secret-body-#{"b" * (2.megabytes + 100)}"
    env =
      Rack::MockRequest.env_for(
        "/drafts.json",
        :method => "POST",
        :input => secret_body,
        "CONTENT_TYPE" => "application/json",
      )
    status, = middleware.call(env)

    expect(status).to eq(413)
    expect(logged_messages.last).to include("reason=body_too_large", "method=POST")
    expect(logged_messages.last).not_to include("super-secret-body")
  end

  it "spills accepted lengthless large-body streams above max_request_body_bytes to a Tempfile and unlinks it" do
    global_setting :max_request_body_bytes, 1024
    global_setting :max_large_request_body_bytes, 10_000

    large_body = "x" * 3000
    captured_tempfile = nil
    inspecting_app =
      lambda do |env|
        captured_tempfile = env["rack.input"]
        [200, {}, [env["rack.input"].read.bytesize.to_s]]
      end

    env = {
      "REQUEST_METHOD" => "POST",
      "PATH_INFO" => "/uploads.json",
      "SCRIPT_NAME" => "",
      "QUERY_STRING" => "",
      "CONTENT_TYPE" => "multipart/form-data; boundary=abc",
      "HTTP_TRANSFER_ENCODING" => "chunked",
      "rack.input" => StringIO.new(large_body),
    }

    status, _, body = described_class.new(inspecting_app).call(env)

    expect(status).to eq(200)
    expect(body).to eq(["3000"])
    expect(captured_tempfile).to be_a(Tempfile)
    expect(captured_tempfile.closed?).to eq(true)
    expect(env["CONTENT_LENGTH"]).to eq("3000")
  end

  it "passes rack.input through untouched on registered large-body routes when max_large_request_body_bytes is 0" do
    global_setting :max_large_request_body_bytes, 0
    original_input = StringIO.new("x" * 5000)

    env = {
      "REQUEST_METHOD" => "POST",
      "PATH_INFO" => "/uploads.json",
      "SCRIPT_NAME" => "",
      "QUERY_STRING" => "",
      "CONTENT_TYPE" => "multipart/form-data; boundary=abc",
      "rack.input" => original_input,
    }

    status, = middleware.call(env)

    expect(status).to eq(200)
    expect(env["rack.input"]).to equal(original_input)
    expect(downstream_captures.last[:body_bytesize]).to eq(5000)
  end

  it "supports plugin registration of additional large-body routes" do
    global_setting :max_request_body_bytes, 1024
    described_class.register_large_body_route(
      method: "POST",
      path_pattern: %r{\A/plugin-custom/upload\z},
      media_types: ["application/octet-stream"],
      max_bytes: 4096,
    )

    env =
      Rack::MockRequest.env_for(
        "/plugin-custom/upload",
        :method => "POST",
        :input => "x" * 2048,
        "CONTENT_TYPE" => "application/octet-stream",
      )
    status, = middleware.call(env)
    expect(status).to eq(200)

    oversized_env =
      Rack::MockRequest.env_for(
        "/plugin-custom/upload",
        :method => "POST",
        :input => "x" * 5000,
        "CONTENT_TYPE" => "application/octet-stream",
      )
    status, = middleware.call(oversized_env)
    expect(status).to eq(413)
  end
end
