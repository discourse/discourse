# frozen_string_literal: true

RSpec.describe "FinalDestination::HTTP timeouts when processing a request" do
  before { WebMock.enable!(except: [:final_destination]) }

  after { WebMock.enable! }

  it "sets timeouts on FinalDestination::HTTP instances initialized during a request" do
    stub_const(FinalDestination::HTTP, :OPEN_TIMEOUT, 0.001) do
      stub_const(FinalDestination::HTTP, :READ_TIMEOUT, 0.002) do
        stub_const(FinalDestination::HTTP, :WRITE_TIMEOUT, 0.003) do
          get "/test_net_http_timeouts.json"

          parsed = response.parsed_body

          expect(parsed["open_timeout"]).to eq(0.001)
          expect(parsed["read_timeout"]).to eq(0.002)
          expect(parsed["write_timeout"]).to eq(0.003)
          expect(parsed["max_retries"]).to eq(0)
          expect(parsed["total_timeout"]).to eq(FinalDestination::REQUEST_LIMITS[:total_timeout])
          expect(parsed["max_body_bytes"]).to eq(FinalDestination::REQUEST_LIMITS[:max_body_bytes])
        end
      end
    end
  end
end
