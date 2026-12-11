# frozen_string_literal: true

describe "Admin editing objects type" do
  let(:admin_objects_setting_editor_page) { PageObjects::Pages::AdminObjectsSettingEditor.new }

  fab!(:admin)
  before { sign_in(admin) }

  context "with translated fields" do
    fab!(:theme)
    let(:site_texts_page) { PageObjects::Pages::AdminSiteTexts.new }
    let(:key) { "resource_sections.getting_started.links.guidelines.label" }

    before do
      theme.set_field(
        target: :settings,
        name: "yaml",
        value: File.read(file_from_fixtures("translatable_objects.yaml", "theme_settings")),
      )
      theme.save!
    end

    it "translates newly added nested resources independently for each category" do
      japanese_category = Fabricate(:category, name: "Japan")
      english_category = Fabricate(:category, name: "Developers")
      parent_theme = Fabricate(:theme)
      theme.update!(component: true)
      parent_theme.add_relative_theme!(:child, theme)
      SiteSetting.default_theme_id = parent_theme.id
      SiteSetting.allowed_user_locales = "all"

      settings = YAML.safe_load(theme.settings_field.value)
      sections = settings.fetch("resource_sections")
      sections["schema"]["properties"]["categories"] = { "type" => "categories" }
      sections["default"].first["categories"] = [english_category.id]
      sections["default"].first["links"].first["translation_key"] = "academy"
      theme.set_field(target: :settings, name: "yaml", value: settings.to_yaml)
      theme.set_field(
        target: :extra_js,
        type: :js,
        name: "discourse/api-initializers/category-resources.gjs",
        value: File.read(file_from_fixtures("category_resources.gjs", "theme_settings")),
      )
      theme.save!

      admin_objects_setting_editor_page
        .visit_theme(theme, "resource_sections")
        .add_object_in_root
        .fill_in_field("translation_key", "japan")
        .fill_in_field("title", "Japan resources")
        .select_categories(japanese_category)
        .add_child_object
        .fill_in_field("translation_key", "academy")
        .fill_in_field("label", "Regional academy")
        .fill_in_field("description", "Learn with your local community")
        .fill_in_field("destination", "/guidelines")
        .save
      expect(page).to have_current_path("/admin/customize/themes/#{theme.id}")

      resource_key = "resource_sections.japan.links.academy"
      admin_objects_setting_editor_page.visit_theme(theme, "resource_sections")
      admin_objects_setting_editor_page.manage_translations
      site_texts_page.select_locale("ja")
      site_texts_page.edit_translation(
        "js.theme_translations.#{theme.id}.#{resource_key}.label",
        locale: "ja",
        theme_id: theme.id,
      )
      site_texts_page.override_translation("地域のアカデミー")
      expect(page).to have_css(".saved")
      site_texts_page.back_to_results
      site_texts_page.edit_translation(
        "js.theme_translations.#{theme.id}.#{resource_key}.description",
        locale: "ja",
        theme_id: theme.id,
      )
      site_texts_page.override_translation("地域のコミュニティで学ぶ")
      expect(page).to have_css(".saved")
      page.refresh
      expect(page).to have_field("site-text-value", with: "地域のコミュニティで学ぶ")

      admin.update!(locale: "ja")
      visit(japanese_category.url)
      expect(page).to have_css(".category-resources a[href='/guidelines']", text: "地域のアカデミー")
      expect(page).to have_css(".category-resources p", text: "地域のコミュニティで学ぶ")
      page.refresh
      expect(page).to have_css(".category-resources a", text: "地域のアカデミー")

      visit(english_category.url)
      expect(page).to have_css(".category-resources a", text: "Community guidelines")
      expect(page).to have_no_css(".category-resources a", text: "地域のアカデミー")

      admin.update!(locale: "en")
      visit(japanese_category.url)
      expect(page).to have_css(".category-resources a", text: "Regional academy")
      expect(page).to have_css(".category-resources p", text: "Learn with your local community")
    end

    it "previews nested keys and opens the component's translations in Site texts" do
      admin_objects_setting_editor_page.visit_theme(theme, "resource_sections")
      admin_objects_setting_editor_page.click_child_link("Community guidelines")
      expect(admin_objects_setting_editor_page).to have_translation_key(key)
      admin_objects_setting_editor_page.manage_translations
      expect(page).to have_current_path("/admin/customize/site_texts?theme_id=#{theme.id}")
      site_texts_page.select_locale("ja")
      site_texts_page.edit_translation(
        "js.theme_translations.#{theme.id}.#{key}",
        locale: "ja",
        theme_id: theme.id,
      )
      # The client shows the language as "<name in the site's language> (<native name>)".
      native_name = LocaleSiteSetting.language_names["en"]["nativeName"]
      language = I18n.t("js.languages.en.name")
      language = "#{language} (#{native_name})" if language != native_name
      expect(page).to have_content(
        I18n.t("admin_js.admin.site_text.default_text_language", language: language),
      )
      site_texts_page.override_translation("ガイドライン")
      expect(page).to have_css(".saved")
      page.refresh
      expect(page).to have_field("site-text-value", with: "ガイドライン")
    end

    it "warns before managing translations with unsaved object text" do
      admin_objects_setting_editor_page.visit_theme(theme, "resource_sections")
      admin_objects_setting_editor_page.fill_in_field("title", "Unsaved title")
      admin_objects_setting_editor_page.manage_translations
      expect(page).to have_css(
        "#dialog-holder",
        text: I18n.t("admin_js.admin.customize.theme.unsaved_changes_alert"),
      )
      click_button(I18n.t("admin_js.admin.customize.theme.stay"))
      expect(admin_objects_setting_editor_page).to have_setting_field("title", "Unsaved title")
      admin_objects_setting_editor_page.manage_translations
      click_button(I18n.t("admin_js.admin.customize.theme.discard"))
      expect(page).to have_current_path("/admin/customize/site_texts?theme_id=#{theme.id}")
      admin_objects_setting_editor_page.visit_theme(theme, "resource_sections")
      expect(admin_objects_setting_editor_page).to have_setting_field("title", "Resources")
    end

    it "refreshes theme translations after saving object text" do
      themes_page = PageObjects::Pages::AdminCustomizeThemes.new
      themes_page.visit(theme)
      expect(themes_page).to have_translation(key, "Community guidelines")
      themes_page.click_edit_objects_setting_button("resource_sections")
      admin_objects_setting_editor_page.click_child_link("Community guidelines")
      admin_objects_setting_editor_page.fill_in_field("label", "Updated guidelines").save

      expect(themes_page).to have_translation(key, "Updated guidelines")
      page.refresh
      expect(themes_page).to have_translation(key, "Updated guidelines")
    end

    it "keeps the editor open and preserves saved values when identifiers are invalid" do
      admin_objects_setting_editor_page.visit_theme(theme, "resource_sections")
      admin_objects_setting_editor_page.click_child_link("Community guidelines")
      admin_objects_setting_editor_page.fill_in_field("translation_key", "Invalid key").save
      expect(admin_objects_setting_editor_page).to have_validation_error
      page.refresh
      admin_objects_setting_editor_page.click_child_link("Community guidelines")
      expect(admin_objects_setting_editor_page).to have_setting_field(
        "translation_key",
        "guidelines",
      )
    end
  end

  describe "when editing a theme setting of objects type" do
    fab!(:theme)

    let(:admin_customize_themes_page) { PageObjects::Pages::AdminCustomizeThemes.new }

    before do
      theme.set_field(
        target: :settings,
        name: "yaml",
        value: File.read(Rails.root.join("spec/fixtures/theme_settings/objects_settings.yaml")),
      )

      theme.save!
    end

    it "displays property labels and descriptions from the locale file" do
      theme.set_field(
        target: :translations,
        name: "en",
        value: File.read(Rails.root.join("spec/fixtures/theme_locales/objects_settings/en.yaml")),
      )

      theme.save!

      admin_objects_setting_editor_page.visit_theme(theme, "objects_setting")

      expect(admin_objects_setting_editor_page).to have_setting_field_description(
        "name",
        "Section Name",
      )

      expect(admin_objects_setting_editor_page).to have_setting_field_label("name", "Name")

      admin_objects_setting_editor_page.click_child_link("link 1")

      expect(admin_objects_setting_editor_page).to have_setting_field_description(
        "name",
        "Name of the link",
      )

      expect(admin_objects_setting_editor_page).to have_setting_field_label("name", "Name")

      expect(admin_objects_setting_editor_page).to have_setting_field_description(
        "url",
        "URL of the link",
      )

      expect(admin_objects_setting_editor_page).to have_setting_field_label("url", "URL")
    end

    it "allows admins to edit an objects theme setting" do
      visit("/admin/customize/themes/#{theme.id}")

      expect(admin_customize_themes_page).to have_no_overriden_setting("objects_setting")

      expect(admin_customize_themes_page).to have_setting_description(
        "objects_setting",
        "This is a description for objects setting",
      )

      admin_objects_theme_setting_editor =
        admin_customize_themes_page.click_edit_objects_setting_button("objects_setting")

      expect(page).to have_current_path(
        "/admin/customize/themes/#{theme.id}/schema/objects_setting",
      )

      admin_objects_theme_setting_editor.fill_in_field("name", "some new name").save

      expect(page).to have_current_path("/admin/customize/themes/#{theme.id}")

      expect(admin_customize_themes_page).to have_overridden_setting("objects_setting")

      admin_objects_theme_setting_editor =
        admin_customize_themes_page.click_edit_objects_setting_button("objects_setting")

      expect(admin_objects_theme_setting_editor).to have_setting_field("name", "some new name")

      admin_objects_theme_setting_editor.back

      admin_customize_themes_page.reset_overridden_setting("objects_setting")

      admin_objects_theme_setting_editor =
        admin_customize_themes_page.click_edit_objects_setting_button("objects_setting")

      expect(admin_objects_theme_setting_editor).to have_setting_field("name", "section 1")
    end

    it "displays the validation errors when an admin tries to save the setting with an invalid value" do
      admin_objects_setting_editor_page
        .visit_theme(theme, "objects_setting")
        .fill_in_field("name", "")
        .click_link("section 2")
        .fill_in_field("name", "")
        .click_child_link("link 1")
        .fill_in_field("name", "")
        .save

      expected_errors =
        %w[/0/name /1/name /1/links/0/name].map do |pointer|
          I18n.t("themes.settings_errors.objects.humanize_required", property_json_pointer: pointer)
        end

      expect(find(".schema-setting-editor__errors")).to have_text(expected_errors.join(" "))
    end

    it "allows an admin to type a decimal into a float property" do
      theme.set_field(target: :settings, name: "yaml", value: <<~YAML)
        ratios:
          type: objects
          default:
            - {}
          schema:
            name: ratio
            properties:
              ratio:
                type: float
      YAML
      theme.save!

      admin_objects_setting_editor_page
        .visit_theme(theme, "ratios")
        .type_in_field("ratio", "7.5")
        .save

      expect(page).to have_current_path("/admin/customize/themes/#{theme.id}")
      expect(theme.reload.settings[:ratios].value).to eq([{ "ratio" => 7.5 }])
    end

    it "allows an admin to edit a theme setting of objects type via the settings editor" do
      visit "/admin/customize/themes/#{theme.id}"

      theme_settings_editor = admin_customize_themes_page.click_theme_settings_editor_button

      theme_settings_editor.set_input(<<~SETTING)
      [
        {
          "setting": "objects_setting",
          "value": [
            {
              "name": "new section",
              "links": [
                {
                  "name": "new link",
                  "url": "https://example.com"
                }
              ]
            }
          ]
        },
        {
          "setting": "objects_with_categories",
          "value": []
        }
      ]
      SETTING

      theme_settings_editor.save

      expect(theme.reload.settings[:objects_setting].value).to eq(
        [
          {
            "links" => [{ "name" => "new link", "url" => "https://example.com" }],
            "name" => "new section",
          },
        ],
      )
    end
  end

  describe "when editing a site setting of objects type" do
    before do
      SiteSetting.load_settings(
        Rails.root.join("spec/fixtures/site_settings/object_settings.yml").to_s,
      )
    end

    it "allows an admin to edit a site setting of objects type via the settings editor" do
      admin_objects_setting_editor_page.visit_setting("objects_setting")
      admin_objects_setting_editor_page.add_object_in_root.fill_in_field("name", "new section").save

      expect(page).to have_current_path("/admin/site_settings/category/required")
      expect(JSON.parse(SiteSetting.objects_setting)).to eq(
        [{ "links" => [], "name" => "new section" }],
      )
    end
  end
end
