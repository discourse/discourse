# frozen_string_literal: true

describe "Block conditions" do
  fab!(:theme) do
    theme_dir = "#{Rails.root.join("spec/fixtures/themes/dev-tools-test-theme")}"
    theme = RemoteTheme.import_theme_from_directory(theme_dir)
    Theme.find(SiteSetting.default_theme_id).child_themes << theme
    theme
  end

  fab!(:admin)
  fab!(:moderator)
  fab!(:trust_level_2_user) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:trust_level_1_user) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:trust_level_0_user) { Fabricate(:user, trust_level: TrustLevel[0]) }
  fab!(:category)
  fab!(:post)
  fab!(:topic) { post.topic }

  let(:blocks) { PageObjects::Components::Blocks.new }

  describe "user, route, setting, and combined conditions" do
    let(:topic_list) { PageObjects::Components::TopicList.new }
    let(:logo) { PageObjects::Components::Logo.new }

    it "hides logged-in and combined blocks for anonymous users" do
      visit("/latest")

      expect(blocks).to have_block("order-first")
      expect(blocks).to have_no_block("user-logged-in")
      expect(blocks).to have_no_block("user-admin")
      expect(blocks).to have_no_block("user-moderator")
      expect(blocks).to have_no_block("user-trust-level-2")
      expect(blocks).to have_no_block("combined-logged-in-tl1")
    end

    it "evaluates logged-in and trust level conditions for TL0 and TL1 users" do
      sign_in(trust_level_0_user)
      visit("/latest")

      expect(blocks).to have_block("user-logged-in")
      expect(blocks).to have_no_block("user-admin")
      expect(blocks).to have_no_block("user-moderator")
      expect(blocks).to have_no_block("user-trust-level-2")
      expect(blocks).to have_no_block("combined-logged-in-tl1")

      sign_in(trust_level_1_user)
      visit("/latest")

      expect(blocks).to have_block("combined-logged-in-tl1")
    end

    it "evaluates TL2 user, route, setting, desktop viewport, and ordering conditions" do
      sign_in(trust_level_2_user)
      visit("/latest")

      expect(blocks).to have_block("user-logged-in")
      expect(blocks).to have_block("user-trust-level-2")
      expect(blocks).to have_no_block("user-admin")
      expect(blocks).to have_no_block("or-admin-or-moderator")

      expect(blocks).to have_block("order-first")
      expect(blocks).to have_block("order-second")
      expect(blocks).to have_block("order-third")
      expect(blocks).to have_block("order-fourth")
      expect(blocks).to have_block("order-fifth")
      expect(blocks.has_blocks_in_order?([1, 2, 3, 4, 5])).to be true
      expect(blocks).to have_block("viewport-desktop")
      expect(blocks).to have_no_block("viewport-mobile")
      expect(blocks).to have_block("setting-badges-enabled")

      expect(blocks).to have_block("route-discovery")
      expect(blocks).to have_no_block("route-category")
      expect(blocks).to have_no_block("route-topic")

      topic_list.click_topic_title(topic)

      expect(blocks).to have_block("route-topic")
      expect(blocks).to have_no_block("route-discovery")

      visit("/c/#{category.slug}/#{category.id}")

      expect(blocks).to have_block("route-discovery")
      expect(blocks).to have_block("route-category")
      expect(blocks).to have_no_block("route-topic")
      expect(blocks).to have_no_block("combined-admin-category")

      visit("/t/#{topic.slug}/#{topic.id}")

      expect(blocks).to have_block("route-topic")
      expect(blocks).to have_no_block("route-discovery")
      expect(blocks).to have_no_block("route-category")

      logo.click

      expect(blocks).to have_block("route-discovery")
      expect(blocks).to have_no_block("route-topic")

      SiteSetting.enable_badges = false
      visit("/latest")

      expect(blocks).to have_block("order-first")
      expect(blocks).to have_no_block("setting-badges-enabled")
    end

    it "shows moderator and OR blocks for moderators" do
      sign_in(moderator)
      visit("/latest")

      expect(blocks).to have_block("user-logged-in")
      expect(blocks).to have_block("user-moderator")
      expect(blocks).to have_no_block("user-admin")
      expect(blocks).to have_block("or-admin-or-moderator")
    end

    it "shows admin, OR, and combined admin category blocks across SPA and direct navigation" do
      sign_in(admin)
      visit("/latest")

      expect(blocks).to have_block("user-logged-in")
      expect(blocks).to have_block("user-admin")
      # Admins are also moderators
      expect(blocks).to have_block("user-moderator")
      expect(blocks).to have_block("or-admin-or-moderator")
      expect(blocks).to have_no_block("combined-admin-category")

      find(".sidebar-section-link", text: category.name).click

      expect(blocks).to have_block("combined-admin-category")

      visit("/c/#{category.slug}/#{category.id}")

      expect(blocks).to have_block("combined-admin-category")
    end

    context "when on mobile viewport", mobile: true do
      before { sign_in(trust_level_2_user) }

      it "shows mobile-only blocks and hides desktop-only blocks" do
        visit("/latest")

        expect(blocks).to have_block("viewport-mobile")
        expect(blocks).to have_no_block("viewport-desktop")
      end
    end
  end
end
