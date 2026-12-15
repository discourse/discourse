# frozen_string_literal: true

RSpec.describe NetHTTPPatch do
  it "bounds Net::HTTP instances created while processing a request" do
    Thread.current[Middleware::ProcessingRequest::PROCESSING_REQUEST_THREAD_KEY] = true
    http = Net::HTTP.new("example.com")

    expect([http.open_timeout, http.read_timeout, http.write_timeout, http.max_retries]).to eq(
      [5, 10, 5, 0],
    )
  ensure
    Thread.current[Middleware::ProcessingRequest::PROCESSING_REQUEST_THREAD_KEY] = nil
  end

  it "leaves Net::HTTP defaults outside a request" do
    expect(Net::HTTP.new("example.com").read_timeout).to eq(60)
  end
end
