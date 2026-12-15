# frozen_string_literal: true

describe Jobs::DiscourseAutomation::CallZapierWebhook do
  before do
    SiteSetting.discourse_automation_enabled = true
    freeze_time
    Jobs.run_immediately!

    stub_request(:post, "https://foo.com/").with(body: "null").to_return(status: 200)
  end

  it "is rate limited" do
    RateLimiter.enable

    expect do
      6.times do
        Jobs.enqueue(Jobs::DiscourseAutomation::CallZapierWebhook, webhook_url: "https://foo.com")
      end
    end.to raise_error(RateLimiter::LimitExceeded)
  end

  it "keeps repeated query parameters in the webhook URL" do
    WebMock::Config.instance.query_values_notation = :flat_array
    query = nil
    stub_request(:post, %r{\Ahttps://foo\.com/}).to_return do |request|
      query = request.uri.query
      { status: 200 }
    end

    Jobs.enqueue(
      Jobs::DiscourseAutomation::CallZapierWebhook,
      webhook_url: "https://foo.com/?tag=red&tag=green",
    )

    expect(query.split("&")).to contain_exactly("tag=red", "tag=green")
  ensure
    WebMock::Config.instance.query_values_notation = :subscript
  end
end
