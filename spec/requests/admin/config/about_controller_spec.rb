# frozen_string_literal: true

describe Admin::Config::AboutController do
  fab!(:admin)
  fab!(:moderator)

  before do
    sign_in(admin)
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "ja|pt_BR"
  end

  describe "#localizations" do
    it "returns localizations for the requested locale" do
      SiteSettingLocalization.create!(setting_name: "title", locale: "ja", value: "日本語タイトル")
      SiteSettingLocalization.create!(
        setting_name: "site_description",
        locale: "pt_BR",
        value: "Descrição",
      )

      get "/admin/config/about/localizations.json", params: { locale: "ja" }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        "locale" => "ja",
        "localizations" => {
          "title" => {
            "value" => "日本語タイトル",
            "cooked" => nil,
          },
        },
      )
    end

    it "does not return blank localizations" do
      localization =
        SiteSettingLocalization.create!(setting_name: "title", locale: "ja", value: "日本語タイトル")
      localization.update_column(:value, "")

      get "/admin/config/about/localizations.json", params: { locale: "ja" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["localizations"]).to be_empty
    end

    it "normalizes hyphenated locale names" do
      get "/admin/config/about/localizations.json", params: { locale: "pt-BR" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["locale"]).to eq("pt_BR")
    end

    it "rejects the site default locale" do
      SiteSetting.default_locale = "en"

      get "/admin/config/about/localizations.json", params: { locale: "en" }

      expect(response.status).to eq(400)
    end

    it "rejects requests when content localization is disabled" do
      SiteSetting.content_localization_enabled = false

      get "/admin/config/about/localizations.json", params: { locale: "ja" }

      expect(response.status).to eq(403)
    end

    it "rejects moderators" do
      sign_in(moderator)

      get "/admin/config/about/localizations.json", params: { locale: "ja" }

      expect(response.status).to eq(404)
    end
  end

  describe "#update_localizations" do
    it "saves localized about settings and logs the change" do
      put "/admin/config/about/localizations.json",
          params: {
            locale: "ja",
            general_settings: {
              name: "日本語タイトル",
              summary: "日本語の説明",
              extended_description: "日本語の **詳細** 説明",
              about_banner_image: "/ignored.png",
            },
            contact_information: {
              community_owner: "日本語の所有者",
              contact_email: "ignored@example.com",
            },
            your_organization: {
              company_name: "日本語会社",
              company_url: "https://example.com/ja",
            },
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("localizations", "title", "value")).to eq("日本語タイトル")
      expect(
        response.parsed_body.dig("localizations", "extended_site_description", "cooked"),
      ).to include("<strong>詳細</strong>")

      expect(response.parsed_body["localizations"].keys).to contain_exactly(
        "extended_site_description",
        "site_description",
        "title",
      )

      staff_action_log = UserHistory.where(action: UserHistory.actions[:custom_staff]).last

      aggregate_failures do
        expect(staff_action_log.custom_type).to eq("update_site_setting_localizations")
        expect(staff_action_log.details).to include("locale: ja")
        expect(staff_action_log.details).to include(
          "setting_names: extended_site_description|site_description|title",
        )
      end
    end

    it "removes a localization when the value is blank" do
      SiteSettingLocalization.create!(
        setting_name: "site_description",
        locale: "ja",
        value: "日本語の説明",
      )

      put "/admin/config/about/localizations.json",
          params: {
            locale: "ja",
            general_settings: {
              summary: "",
            },
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["localizations"]).to be_empty
    end

    it "rejects unsupported locales" do
      put "/admin/config/about/localizations.json",
          params: {
            locale: "de",
            general_settings: {
              name: "Deutsch",
            },
          }

      expect(response.status).to eq(400)
    end

    it "rejects updates when content localization is disabled" do
      SiteSetting.content_localization_enabled = false

      put "/admin/config/about/localizations.json",
          params: {
            locale: "ja",
            general_settings: {
              name: "日本語タイトル",
            },
          }

      expect(response.status).to eq(403)
    end

    it "rejects moderator updates" do
      sign_in(moderator)

      put "/admin/config/about/localizations.json",
          params: {
            locale: "ja",
            general_settings: {
              name: "日本語タイトル",
            },
          }

      expect(response.status).to eq(404)
    end
  end

  describe "#update" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: about.save.general
      it "saves the general section and cooks the extended description" do
        put "/admin/config/about.json",
            params: {
              general_settings: {
                name: "New title",
                summary: "New summary",
                extended_description: "**bold**",
                community_title: "Short",
              },
            }

        expect(response.status).to eq(200)
        expect(SiteSetting.title).to eq("New title")
        expect(SiteSetting.site_description).to eq("New summary")
        expect(SiteSetting.extended_site_description).to eq("**bold**")
        expect(SiteSetting.extended_site_description_cooked).to include("<strong>bold</strong>")
        expect(SiteSetting.short_site_description).to eq("Short")
      end

      # parity: about.save.contact-and-organization
      it "saves the contact and organization sections" do
        put "/admin/config/about.json",
            params: {
              contact_information: {
                community_owner: "Owner",
                contact_email: "owner@example.com",
                contact_url: "https://example.com/contact",
                contact_username: admin.username,
              },
              your_organization: {
                company_name: "ACME",
                company_url: "https://acme.example.com",
              },
            }

        expect(response.status).to eq(200)
        expect(SiteSetting.community_owner).to eq("Owner")
        expect(SiteSetting.contact_email).to eq("owner@example.com")
        expect(SiteSetting.site_contact_username).to eq(admin.username)
        expect(SiteSetting.company_name).to eq("ACME")
      end

      # parity: about.save.extra-groups
      it "saves the extra groups section" do
        group = Fabricate(:group)

        put "/admin/config/about.json",
            params: {
              extra_groups: {
                groups: group.id.to_s,
                initial_members: 12,
                order: "alphabetically",
                show_description: false,
              },
            }

        expect(response.status).to eq(200)
        expect(SiteSetting.about_page_extra_groups_map).to eq([group.id])
        expect(SiteSetting.about_page_extra_groups_initial_members).to eq(12)
        expect(SiteSetting.about_page_extra_groups_order).to eq("alphabetically")
        expect(SiteSetting.about_page_extra_groups_show_description).to eq(false)
      end

      # parity: about.save.invalid
      # Today an invalid value fails inside SiteSetting::Update's `try` block;
      # the controller handles no generic failure, so the response is an empty
      # 204 and nothing from the request is saved.
      it "answers an invalid value with an empty 204 and saves nothing" do
        put "/admin/config/about.json",
            params: {
              contact_information: {
                community_owner: "Owner",
                contact_email: "not an email",
              },
            }

        expect(response.status).to eq(204)
        expect(response.body).to be_empty
        expect(SiteSetting.community_owner).to eq("")
        expect(SiteSetting.contact_email).to eq("")
      end
    end

    # parity: about.save.access
    it "returns 404 for a moderator" do
      sign_in(moderator)

      put "/admin/config/about.json", params: { general_settings: { name: "x" } }

      expect(response.status).to eq(404)
      expect(SiteSetting.title).not_to eq("x")
    end
  end
end
