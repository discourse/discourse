# frozen_string_literal: true

RSpec.describe DiscourseSubscriptions::AdminController do
  let(:admin) { Fabricate(:admin) }

  before do
    sign_in(admin)
    SiteSetting.discourse_subscriptions_enabled = true
  end

  it "is a subclass of AdminController" do
    expect(DiscourseSubscriptions::AdminController < ::Admin::AdminController).to eq(true)
  end

  it "is ok" do
    get "/s/admin.json"
    expect(response.status).to eq(200)
  end

  # parity: plugin-subscriptions.campaign.refresh
  it "queues a campaign data refresh" do
    expect_enqueued_with(job: :manually_update_campaign_data) { post "/s/admin/refresh.json" }

    expect(response.status).to eq(200)
  end

  # parity: plugin-subscriptions.campaign.create
  it "creates the campaign and reports Stripe errors as a JSON error" do
    DiscourseSubscriptions::Campaign.any_instance.expects(:create_campaign).once
    post "/s/admin/create-campaign.json"
    expect(response.status).to eq(200)

    DiscourseSubscriptions::Campaign
      .any_instance
      .stubs(:create_campaign)
      .raises(StandardError, "nope")
    post "/s/admin/create-campaign.json"
    expect(response.status).to eq(422)
    expect(response.parsed_body["errors"]).to eq(["nope"])
  end

  # parity: plugin-subscriptions.campaign.access
  it "returns 403 for a moderator (these routes have no admin constraint)" do
    sign_in(Fabricate(:moderator))

    post "/s/admin/refresh.json"

    expect(response.status).to eq(403)
  end
end
