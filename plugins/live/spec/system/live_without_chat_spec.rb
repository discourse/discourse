# frozen_string_literal: true

describe "Live with Chat disabled" do
  fab!(:topic, :topic_with_op)

  let(:discovery) { PageObjects::Pages::Discovery.new }

  before do
    SiteSetting.live_enabled = true
    SiteSetting.chat_enabled = false
  end

  it "shows the latest topics to anonymous visitors" do
    visit("/latest")

    expect(discovery.topic_list).to have_topic(topic)
  end
end
