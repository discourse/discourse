# frozen_string_literal: true

describe "OIDC user field mappings" do
  fab!(:user) { Fabricate(:user, email: "oidc-user@example.test", username: "oidc_user") }

  fab!(:dropdown_field) do
    Fabricate(:user_field, field_type: "dropdown", requirement: "optional").tap do |field|
      field.user_field_options.create!(value: "Engineering")
      field.user_field_options.create!(value: "Sales")
    end
  end

  fab!(:group) { Fabricate(:group, name: "oidc-reviewers", full_name: "Privileged Reviewers") }

  fab!(:restricted_category) do
    Fabricate(:category, name: "OIDC Restricted", read_restricted: true).tap do |category|
      category.set_permissions(group => :full)
      category.save!
    end
  end

  fab!(:restricted_topic) { Fabricate(:topic, category: restricted_category) }

  fab!(:automation) { Fabricate(:automation, script: "add_user_to_group_through_custom_field") }

  before do
    SiteSetting.openid_connect_discovery_document =
      "https://id.example.test/.well-known/openid-configuration"
    SiteSetting.openid_connect_client_id = "client_id"
    SiteSetting.openid_connect_client_secret = "client_secret"
    SiteSetting.openid_connect_enabled = true
    SiteSetting.openid_connect_match_by_email = true
    SiteSetting.openid_connect_user_field_mappings = [
      { "claim" => "department", "user_field_id" => dropdown_field.id },
    ].to_json
    SiteSetting.discourse_automation_enabled = true

    stub_request(:get, SiteSetting.openid_connect_discovery_document).to_return(
      body: {
        issuer: "https://id.example.test/",
        authorization_endpoint: "https://id.example.test/authorize",
        token_endpoint: "https://id.example.test/token",
        userinfo_endpoint: "https://id.example.test/userinfo",
        jwks_uri: "https://id.example.test/jwks",
      }.to_json,
    )

    automation.upsert_field!(
      "custom_field_name",
      "custom_field",
      { value: dropdown_field.id },
      target: "script",
    )

    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:oidc] = OmniAuth::AuthHash.new(
      provider: "oidc",
      uid: "oidc-uid-1",
      info: {
        name: "OIDC User",
        email: user.email,
        nickname: user.username,
      },
      extra: {
        raw_info: {
          email_verified: true,
          email: user.email,
          name: "OIDC User",
          department: "Privileged Reviewers",
        },
      },
    )
    Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:oidc]
  end

  after do
    OmniAuth.config.test_mode = false
    OmniAuth.config.mock_auth[:oidc] = nil
    Rails.application.env_config["omniauth.auth"] = nil
  end

  it "does not store an unlisted claim value or grant the matching group's access" do
    sign_in(user)
    get "/t/#{restricted_topic.slug}/#{restricted_topic.id}.json"
    expect(response.status).to eq(404)

    get "/auth/oidc/callback"
    expect(response.status).to eq(302)

    expect(user.reload.custom_fields["user_field_#{dropdown_field.id}"]).to be_nil

    automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

    expect(user.reload.in_any_groups?([group.id])).to eq(false)

    get "/t/#{restricted_topic.slug}/#{restricted_topic.id}.json"
    expect(response.status).to eq(404)
  end

  context "with a multiselect field and an array claim" do
    fab!(:multiselect_field) do
      Fabricate(:user_field, field_type: "multiselect", requirement: "optional").tap do |field|
        %w[Research Europe Contractors].each do |value|
          field.user_field_options.create!(value: value)
        end
        field.user_field_options.create!(value: "Research, Europe")
      end
    end

    fab!(:europe_group) { Fabricate(:group, name: "europe-readers", full_name: "Europe") }

    fab!(:europe_category) do
      Fabricate(:category, name: "Europe Only", read_restricted: true).tap do |category|
        category.set_permissions(europe_group => :full)
        category.save!
      end
    end

    fab!(:europe_topic) { Fabricate(:topic, category: europe_category) }

    fab!(:research_europe_group) do
      Fabricate(:group, name: "research-europe", full_name: "Research, Europe")
    end

    fab!(:contractors_group) { Fabricate(:group, name: "contractors", full_name: "Contractors") }

    before do
      SiteSetting.openid_connect_user_field_mappings = [
        { "claim" => "department", "user_field_id" => multiselect_field.id },
      ].to_json

      automation.upsert_field!(
        "custom_field_name",
        "custom_field",
        { value: multiselect_field.id },
        target: "script",
      )

      OmniAuth.config.mock_auth[:oidc][:extra][:raw_info][:department] = [
        "Research, Europe",
        "Contractors",
      ]
      Rails.application.env_config["omniauth.auth"] = OmniAuth.config.mock_auth[:oidc]
    end

    it "does not grant a group named by a fragment of a claim value" do
      sign_in(user)
      get "/t/#{europe_topic.slug}/#{europe_topic.id}.json"
      expect(response.status).to eq(404)

      get "/auth/oidc/callback"
      expect(response.status).to eq(302)

      automation.trigger!("kind" => DiscourseAutomation::Triggers::RECURRING)

      expect(user.reload.in_any_groups?([europe_group.id])).to eq(false)
      expect(user.reload.in_any_groups?([research_europe_group.id])).to eq(true)
      expect(user.reload.in_any_groups?([contractors_group.id])).to eq(true)

      get "/t/#{europe_topic.slug}/#{europe_topic.id}.json"
      expect(response.status).to eq(404)

      expect(user.reload.user_fields[multiselect_field.id.to_s]).to eq(
        ["Research, Europe", "Contractors"],
      )
    end
  end
end
