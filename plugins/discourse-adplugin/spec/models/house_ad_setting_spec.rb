# frozen_string_literal: true

describe AdPlugin::HouseAdSetting do
  let(:defaults) { AdPlugin::HouseAdSetting::DEFAULTS }

  before { enable_current_plugin }

  describe ".all" do
    subject(:setting) { AdPlugin::HouseAdSetting.all }

    it "returns defaults when nothing has been set" do
      expect(setting).to eq(defaults)
    end

    it "returns defaults and overrides" do
      AdPlugin.pstore_set("ad-setting:topic_list_top", "Banner")
      expect(setting[:topic_list_top]).to eq("Banner")
      expect(setting.except(:topic_list_top)).to eq(defaults.except(:topic_list_top))
    end
  end

  describe ".update" do
    before do
      AdPlugin::HouseAd.create(name: "Banner", html: "<p>Banner</p>")
      AdPlugin::HouseAd.create(name: "Donate", html: "<p>Donate</p>")
    end

    it "can set override for the first time" do
      expect { AdPlugin::HouseAdSetting.update(:topic_list_top, "Banner|Donate") }.to change {
        PluginStoreRow.count
      }.by(1)
      expect(AdPlugin::HouseAdSetting.all[:topic_list_top]).to eq("Banner|Donate")
    end

    it "can set the above site header override" do
      AdPlugin::HouseAd.create(name: "Header", html: "<p>Header</p>")
      expect { AdPlugin::HouseAdSetting.update(:above_site_header, "Header") }.to change {
        PluginStoreRow.count
      }.by(1)
      expect(AdPlugin::HouseAdSetting.all[:above_site_header]).to eq("Header")
    end

    it "can update an existing override" do
      AdPlugin.pstore_set("ad-setting:topic_list_top", "Banner")
      expect { AdPlugin::HouseAdSetting.update(:topic_list_top, "Banner|Donate") }.to_not change {
        PluginStoreRow.count
      }
      expect(AdPlugin::HouseAdSetting.all[:topic_list_top]).to eq("Banner|Donate")
    end

    it "removes ad names that don't exist" do
      AdPlugin::HouseAdSetting.update(:topic_list_top, "Coupon|Banner|Donate")
      expect(AdPlugin::HouseAdSetting.all[:topic_list_top]).to eq("Banner|Donate")
    end

    it "can reset to default" do
      AdPlugin.pstore_set("ad-setting:topic_list_top", "Banner")
      expect { AdPlugin::HouseAdSetting.update(:topic_list_top, "") }.to change {
        PluginStoreRow.count
      }.by(-1)
      expect(AdPlugin::HouseAdSetting.all[:topic_list_top]).to eq("")
    end

    it "raises error on invalid setting name" do
      expect { AdPlugin::HouseAdSetting.update(:nope, "Click Me") }.to raise_error(
        Discourse::NotFound,
      )
      expect(AdPlugin.pstore_get("ad-setting:nope")).to be_nil
    end

    it "raises error on invalid value" do
      expect { AdPlugin::HouseAdSetting.update(:topic_list_top, "<script>") }.to raise_error(
        Discourse::InvalidParameters,
      )
      expect(AdPlugin::HouseAdSetting.all[:topic_list_top]).to eq("")
    end
  end

  describe ".publish_settings" do
    fab!(:anon_ad) do
      Fabricate(
        :house_ad,
        name: "anon-ad",
        html: '<div id="anon-banner" style="color: red" data-campaign="spring">anon ad</div>',
        visible_to_anons: true,
        visible_to_logged_in_users: false,
      )
    end

    fab!(:logged_in_ad) do
      Fabricate(
        :house_ad,
        name: "logged-in-ad",
        html:
          '<section id="logged-in-banner" data-track="true"><a href="https://example.com" target="_blank" rel="noopener">logged-in ad</a></section>',
        visible_to_anons: false,
        visible_to_logged_in_users: true,
      )
    end

    before { AdPlugin::HouseAdSetting.update("topic_list_top", "logged-in-ad|anon-ad") }

    it "pushes the anonymous set and pings members without naming their creatives" do
      messages = MessageBus.track_publish { AdPlugin::HouseAdSetting.publish_settings }

      anonymous = messages.find { |m| m.channel == AdPlugin::HouseAdSetting::ANONYMOUS_CHANNEL }
      changed = messages.find { |m| m.channel == AdPlugin::HouseAdSetting::CHANGED_CHANNEL }

      expect(anonymous.data[:creatives].keys).to contain_exactly("anon-ad")
      expect(anonymous.group_ids).to eq(nil)

      expect(changed.data).to eq(refresh: true)
      expect(changed.group_ids).to eq([Group::AUTO_GROUPS[:trust_level_0]])

      # The member channel used to carry every logged in creative, restricted or not.
      expect(messages.map { |m| m.data.to_json }.join).not_to include("logged-in-banner")
    end

    it "serves the anonymous set to a nil or anonymous scope" do
      anon_payload = AdPlugin::HouseAdSetting.settings_and_ads(nil)
      anonymous_guardian_payload = AdPlugin::HouseAdSetting.settings_and_ads(Guardian.new(nil))

      expect(anon_payload).to eq(anonymous_guardian_payload)
      expect(anon_payload[:creatives].keys).to contain_exactly("anon-ad")
    end
  end
end
