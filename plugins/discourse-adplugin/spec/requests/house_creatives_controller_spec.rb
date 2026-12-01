# frozen_string_literal: true

RSpec.describe AdPlugin::HouseCreativesController do
  fab!(:group)
  fab!(:category)
  fab!(:private_category) { Fabricate(:private_category, group: group) }
  fab!(:member) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:visitor, :user) { Fabricate(:user, refresh_auto_groups: true) }

  let(:changed_channel) { AdPlugin::HouseAdSetting::CHANGED_CHANNEL }
  let(:anonymous_channel) { AdPlugin::HouseAdSetting::ANONYMOUS_CHANNEL }

  let!(:everyone_ad) do
    AdPlugin::HouseAd.create(
      name: "everyone-ad",
      html: "<div>EVERYONE</div>",
      visible_to_anons: true,
      visible_to_logged_in_users: true,
    )
  end

  let!(:vip_ad) do
    AdPlugin::HouseAd.create(
      name: "vip-ad",
      html: "<div>VIP OFFER</div>",
      visible_to_anons: false,
      visible_to_logged_in_users: true,
      group_ids: [group.id],
    )
  end

  let!(:category_ad) do
    AdPlugin::HouseAd.create(
      name: "category-ad",
      html: "<div>PRIVATE CATEGORY OFFER</div>",
      visible_to_anons: false,
      visible_to_logged_in_users: true,
      group_ids: [Group::AUTO_GROUPS[:everyone]],
      category_ids: [private_category.id],
    )
  end

  # Delivered to everyone, so the payload decides which of its two targets it may
  # name back to each viewer.
  let!(:mixed_ad) do
    AdPlugin::HouseAd.create(
      name: "mixed-ad",
      html: "<div>MIXED OFFER</div>",
      visible_to_anons: false,
      visible_to_logged_in_users: true,
      group_ids: [Group::AUTO_GROUPS[:everyone]],
      category_ids: [category.id, private_category.id],
    )
  end

  before do
    enable_current_plugin
    group.add(member)
    AdPlugin::HouseAdSetting.update("topic_list_top", "everyone-ad|vip-ad|category-ad|mixed-ad")
  end

  def poll(poll_channel, last_id = 0)
    post "/message-bus/#{SecureRandom.hex}/poll?dlp=t", params: { poll_channel => last_id }
    expect(response.status).to eq(200)
    response.parsed_body.select { |message| message["channel"] == poll_channel }
  end

  describe "#show" do
    it "returns only the creatives the logged in viewer's groups and categories allow" do
      sign_in(visitor)

      get "/ad_plugin/house_creatives.json"

      expect(response.parsed_body["creatives"].keys).to contain_exactly("everyone-ad", "mixed-ad")
    end

    it "names only the target categories the logged in viewer can see" do
      sign_in(visitor)

      get "/ad_plugin/house_creatives.json"

      expect(response.parsed_body.dig("creatives", "mixed-ad", "category_ids")).to eq([category.id])
      category_ids =
        response.parsed_body["creatives"].values.flat_map { |creative| creative["category_ids"] }
      expect(category_ids).not_to include(private_category.id)
    end

    it "returns restricted creatives to a viewer allowed to see them" do
      sign_in(member)

      get "/ad_plugin/house_creatives.json"

      expect(response.parsed_body["creatives"].keys).to contain_exactly(
        "everyone-ad",
        "vip-ad",
        "category-ad",
        "mixed-ad",
      )
      expect(response.parsed_body.dig("creatives", "mixed-ad", "category_ids")).to contain_exactly(
        category.id,
        private_category.id,
      )
    end

    it "returns the same creatives as /site.json to anonymous viewers" do
      get "/site.json"
      site_creatives = response.parsed_body.dig("house_creatives", "creatives")

      get "/ad_plugin/house_creatives.json"

      expect(response.parsed_body["creatives"]).to eq(site_creatives)
      expect(response.parsed_body["creatives"].keys).to contain_exactly("everyone-ad")
    end
  end

  describe "the member channel" do
    it "carries no creatives, so editing a restricted ad discloses nothing to a non-member" do
      sign_in(visitor)
      position = MessageBus.last_id(changed_channel)

      vip_ad.update!(html: "<div>VIP OFFER UPDATED</div>")
      category_ad.update!(html: "<div>PRIVATE CATEGORY OFFER UPDATED</div>")

      messages = poll(changed_channel, position)

      expect(messages).not_to be_empty
      expect(messages.map { |message| message["data"] }).to all(eq("refresh" => true))
      expect(messages.to_s).not_to include("VIP OFFER")
      expect(messages.to_s).not_to include("PRIVATE CATEGORY OFFER")
    end

    it "is closed to anonymous viewers" do
      position = MessageBus.last_id(changed_channel)

      everyone_ad.update!(html: "<div>EVERYONE UPDATED</div>")

      expect(poll(changed_channel, position)).to all(include("channel" => "/__status"))
    end
  end

  describe "the anonymous channel" do
    it "pushes the anonymous set to viewers who never have to ask for it" do
      position = MessageBus.last_id(anonymous_channel)

      everyone_ad.update!(html: "<div>EVERYONE UPDATED</div>")

      messages = poll(anonymous_channel, position)

      expect(messages).not_to be_empty
      expect(messages.map { |message| message.dig("data", "creatives") }).to all(
        include("everyone-ad" => include("html" => everyone_ad.html)),
      )
      expect(messages.to_s).not_to include(vip_ad.html)
    end
  end
end
