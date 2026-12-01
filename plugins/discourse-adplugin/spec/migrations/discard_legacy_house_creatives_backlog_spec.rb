# frozen_string_literal: true

require Rails.root.join(
          "plugins/discourse-adplugin/db/post_migrate/20261127220627_discard_legacy_house_creatives_backlog.rb",
        )
require "message_bus/backends/redis"

RSpec.describe DiscardLegacyHouseCreativesBacklog, type: :request do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

  let(:channel) { DiscardLegacyHouseCreativesBacklog::LEGACY_CHANNEL }

  # What the pre-fix broadcast left behind: every logged in user, whether or not
  # they were in the group, could read this backlog entry.
  let(:legacy_payload) do
    {
      settings: {
        topic_list_top: "vip-offer",
      },
      creatives: {
        "vip-offer" => {
          id: 7,
          html: "<div>VIP OFFER</div>",
          category_ids: [],
          routes: [],
        },
      },
    }
  end

  def poll(last_id = 0)
    post "/message-bus/#{SecureRandom.hex}/poll?dlp=t", params: { channel => last_id }
    expect(response.status).to eq(200)
    response.parsed_body.select { |message| message["channel"] == channel }
  end

  it "stops replaying a payload published before the fix" do
    MessageBus.publish(
      channel,
      legacy_payload,
      group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
      max_backlog_size: 100,
    )
    sign_in(user)
    expect(poll.to_s).to include("VIP OFFER")

    described_class.new.up

    messages = poll
    expect(messages.to_s).not_to include("VIP OFFER")
    expect(messages.map { |message| message["data"] }).to all(
      eq("creatives" => {}, "settings" => {}),
    )
  end

  it "leaves the channel alone on a site that never used it" do
    MessageBus.stubs(:last_id).returns(0)

    messages = MessageBus.track_publish(channel) { described_class.new.up }

    expect(messages).to be_empty
  end

  it "fails instead of deferring cleanup while Redis is read-only" do
    backend = MessageBus::Backends::Redis.new(clear_every: 100)
    redis = mock("redis")
    redis.stubs(:evalsha).raises(Redis::ReadOnlyError)
    backend.stubs(:pub_redis).returns(redis)
    MessageBus.stubs(:backend_instance).returns(backend)
    MessageBus.stubs(:last_id).returns(1)

    expect { described_class.new.up }.to raise_error(Redis::ReadOnlyError)
    expect(backend.clear_every).to eq(100)
  end
end
