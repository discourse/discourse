# frozen_string_literal: true

RSpec.describe Admin::Config::MemberOnboardingController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:custom_item) do
    {
      title: "Introduce yourself",
      description: "Say hello to the community.",
      link_type: "topic",
      url: "/t/welcome/123",
      button_text: "Say hello",
    }
  end

  def seed(seed_key) = MemberOnboarding::Item.find_by!(seed_key:)

  def save(items, revision:)
    put "/admin/config/member-onboarding.json", params: { items:, revision: }, as: :json
  end

  def current_revision
    get "/admin/config/member-onboarding.json"
    response.parsed_body["revision"]
  end

  before { SiteSetting.enable_member_onboarding = true }

  describe "#show" do
    it "returns the seeded checklist with its suggestions" do
      sign_in(admin)

      get "/admin/config/member-onboarding.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["revision"]).to be_a(String)
      expect(response.parsed_body["max_items"]).to eq(MemberOnboarding::Item::MAX_ITEMS)
      expect(response.parsed_body["unmodified_seed_ids"]).to eq(
        %w[profile_picture profile guidelines notifications].map { |key| seed(key).id },
      )
      expect(response.parsed_body["items"]).to eq(
        [
          {
            "id" => seed("profile_picture").id,
            "title" => "Add a profile picture",
            "description" => "Add a picture to make your profile stand out.",
            "button_text" => "Add picture",
            "link_type" => "account",
            "url" => "/my/preferences/account",
          },
          {
            "id" => seed("profile").id,
            "title" => "Complete your profile",
            "description" => "Fill out your bio and other details so we can get to know you.",
            "button_text" => "Complete profile",
            "link_type" => "profile",
            "url" => "/my/preferences/profile",
          },
          {
            "id" => seed("guidelines").id,
            "title" => "Read community guidelines",
            "description" => "Learn about our community and how to participate here.",
            "button_text" => "Read guidelines",
            "link_type" => "custom",
            "url" => "/guidelines",
          },
        ],
      )
      expect(response.parsed_body["suggestions"]).to eq(
        [
          {
            "id" => seed("notifications").id,
            "title" => "Set up your notifications",
            "description" => "Turn on push notifications to keep up to speed with the community.",
            "button_text" => "Set up notifications",
            "link_type" => "notifications",
            "url" => "/my/preferences/notifications",
          },
        ],
      )
    end

    it "restricts access to administrators" do
      get "/admin/config/member-onboarding.json"
      expect(response.status).to eq(404)

      sign_in(user)
      get "/admin/config/member-onboarding.json"
      expect(response.status).to eq(404)

      sign_in(moderator)
      get "/admin/config/member-onboarding.json"
      expect(response.status).to eq(403)
    end

    it "returns 404 when the feature is disabled" do
      sign_in(admin)
      SiteSetting.enable_member_onboarding = false

      get "/admin/config/member-onboarding.json"

      expect(response.status).to eq(404)
    end
  end

  describe "#update" do
    before { sign_in(admin) }

    it "saves a custom item, drops the removed seeds into the suggestions and returns the new state" do
      save([custom_item], revision: current_revision)

      expect(response.status).to eq(200)
      created = MemberOnboarding::Item.find_by!(title: "Introduce yourself")
      expect(response.parsed_body["items"]).to eq(
        [custom_item.stringify_keys.merge("id" => created.id)],
      )
      expect(response.parsed_body["suggestions"].map { |entry| entry["id"] }).to eq(
        %w[profile_picture profile guidelines notifications].map { |key| seed(key).id },
      )
      expect(response.parsed_body["revision"]).not_to eq(nil)

      get "/admin/config/member-onboarding.json"
      expect(response.parsed_body["items"].map { |entry| entry["id"] }).to eq([created.id])
    end

    it "returns edited seeds to the suggestions and restores them without losing edits" do
      get "/admin/config/member-onboarding.json"
      initial = response.parsed_body
      edited = initial["items"].first.merge("title" => "Choose your avatar")
      remaining = initial["items"].drop(1)

      save([edited, *remaining], revision: initial["revision"])
      expect(response.status).to eq(200)
      expect(response.parsed_body["unmodified_seed_ids"]).not_to include(edited["id"])

      save(remaining, revision: current_revision)
      expect(response.status).to eq(200)
      expect(response.parsed_body["items"]).to eq(remaining)
      expect(response.parsed_body["suggestions"]).to eq([edited, *initial["suggestions"]])

      save([*remaining, edited], revision: current_revision)
      expect(response.status).to eq(200)
      expect(response.parsed_body["items"]).to eq([*remaining, edited])
    end

    it "rejects a stale revision with a conflict and keeps the saved checklist" do
      stale_revision = current_revision
      save([custom_item], revision: stale_revision)
      saved = response.parsed_body

      save([], revision: stale_revision)

      expect(response.status).to eq(409)
      get "/admin/config/member-onboarding.json"
      expect(response.parsed_body).to eq(saved)
    end

    it "rejects invalid items with the validation errors and keeps the saved checklist" do
      revision = current_revision

      save([custom_item.merge(url: "javascript:alert(1)")], revision:)

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"]).to be_present
      expect(current_revision).to eq(revision)
    end

    it "rejects item ids that are not part of the checklist" do
      revision = current_revision

      save([custom_item.merge(id: 0)], revision:)

      expect(response.status).to eq(400)
      expect(current_revision).to eq(revision)
    end

    it "rejects writes from members and moderators" do
      sign_in(user)
      save([custom_item], revision: "anything")
      expect(response.status).to eq(404)

      sign_in(moderator)
      save([custom_item], revision: "anything")
      expect(response.status).to eq(403)
    end

    it "returns 404 when the feature is disabled" do
      SiteSetting.enable_member_onboarding = false

      save([custom_item], revision: "anything")

      expect(response.status).to eq(404)
    end

    it "accepts the chat link type registered by the chat plugin" do
      skip "chat plugin not loaded" if !defined?(Chat)

      save(
        [custom_item.merge(link_type: "chat", url: "/chat/c/general/1")],
        revision: current_revision,
      )

      expect(response.status).to eq(200)
    end
  end
end
