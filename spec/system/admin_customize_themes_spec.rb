# frozen_string_literal: true

describe "Admin Customize Themes" do
  fab!(:color_scheme) do
    Fabricate(:color_scheme, base_scheme_id: ColorScheme::NAMES_TO_ID_MAP["Light"])
  end
  fab!(:theme) { Fabricate(:theme, name: "Cool theme 1", user_selectable: true) }
  fab!(:admin) { Fabricate(:admin, locale: "en") }

  let(:theme_page) { PageObjects::Pages::AdminCustomizeThemes.new }
  let(:themes_page) { PageObjects::Pages::AdminCustomizeThemesConfigArea.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }
  let(:code_editor) { PageObjects::Components::CodeEditor.new }

  before { sign_in(admin) }

  describe "when visiting the page to customize a single theme" do
    # parity: themes.show.color-palettes
    it "keeps the sidebar link active and lets admins update both color schemes" do
      theme_page.visit(theme)
      expect(sidebar).to have_active_link("admin_themes_and_components")

      light_settings = find(".theme-settings__light-color-scheme")
      dark_settings = find(".theme-settings__dark-color-scheme")

      expect(light_settings).to have_no_css(".submit-light-edit, .cancel-light-edit")
      expect(dark_settings).to have_no_css(".submit-dark-edit, .cancel-dark-edit")

      light_settings.find(".color-palette-picker").click
      light_settings.find(".color-palette-picker-row[data-value='#{color_scheme.id}']").click
      light_settings.find(".submit-light-edit").click

      expect(light_settings.find(".setting-value")).to have_content(color_scheme.name)
      expect(light_settings).to have_no_css(".submit-light-edit, .cancel-light-edit")
      expect(light_settings).to have_link(
        I18n.t("admin_js.admin.customize.theme.edit_colors"),
        href: "/admin/config/colors/#{color_scheme.id}",
      )

      dark_settings.find(".color-palette-picker").click
      dark_settings.find(".color-palette-picker-row[data-value='#{color_scheme.id}']").click
      dark_settings.find(".submit-dark-edit").click

      expect(dark_settings.find(".setting-value")).to have_content(color_scheme.name)
      expect(dark_settings).to have_no_css(".submit-dark-edit, .cancel-dark-edit")
      expect(dark_settings).to have_link(
        I18n.t("admin_js.admin.customize.theme.edit_colors"),
        href: "/admin/config/colors/#{color_scheme.id}",
      )
    end

    # parity: themes.show.delete
    it "lets admins delete a local theme without offering to change its source" do
      theme_page.visit(theme)
      expect(theme_page).to have_back_button_to_themes_page
      expect(page).to have_no_button(I18n.t("admin_js.admin.customize.theme.change_source.button"))

      theme_page.click_delete_button_and_confirm

      expect(PageObjects::Components::Toasts.new).to have_success(
        I18n.t("admin_js.admin.customize.theme.delete_success", theme: theme.name),
      )

      expect(page).to have_current_path("/admin/config/customize/themes")
      expect(themes_page).to have_no_theme(theme.name)
    end
  end

  describe "when editing a local theme" do
    # parity: themes.edit.saved-value
    it "The saved value is present in the editor" do
      theme.set_field(target: "common", name: "head_tag", value: "console.log('test')", type_id: 0)
      theme.save!

      visit("/admin/customize/themes/#{theme.id}/common/head_tag/edit")

      expect(code_editor).to have_value_including("console.log('test')")
    end

    # parity: themes.edit.js
    it "can edit the js field" do
      visit("/admin/customize/themes/#{theme.id}/common/js/edit")

      expect(code_editor).to have_value_including("// Your code here")
      code_editor.set_input("console.log('test')\n")
      find(".save-theme").click

      expect(theme.theme_fields.find_by(target_id: Theme.targets[:extra_js])&.value).to start_with(
        "console.log('test')\n",
      )

      # Check content is loaded from db correctly
      theme
        .theme_fields
        .find_by(target_id: Theme.targets[:extra_js])
        .update!(value: "console.log('second test')")
      visit("/admin/customize/themes/#{theme.id}/common/js/edit")

      expect(code_editor).to have_value_including("console.log('second test')")
    end

    # parity: themes.edit.field-description
    it "shows the description of the field the admin switches to" do
      theme_page.visit_editor(theme)

      expect(theme_page).to have_editor_field_description("scss")

      theme_page.click_editor_field("head_tag")

      expect(theme_page).to have_editor_field_description("head_tag")
    end
  end

  # parity: themes.show.system-read-only
  it "cannot edit js, upload files or delete system themes" do
    theme.update_columns(id: -10)
    theme_page.visit(theme)
    expect(page).to have_css(".system-theme-info")
    expect(page).to have_css(".title button")
    expect(page).to have_no_css(".title button svg")
    expect(page).to have_no_css(".edit-code")
    expect(page).to have_no_css("button.upload")
    expect(page).to have_no_css(".delete")
  end

  # parity: themes.show.system-read-only
  it "hides unnecessary sections and buttons for system themes" do
    theme.set_field(
      target: :extra_js,
      name: "discourse/api-initializers/test.js",
      value: "console.log('second test')",
    )
    yaml = <<~YAML
      enable_welcome_banner:
        default: true
        description: "Overrides the core `enable welcome banner` site setting"
    YAML
    theme.set_field(target: :settings, name: "yaml", value: yaml)
    theme.save!

    theme_page.visit(theme)
    expect(page).to have_css(".created-by")
    expect(page).to have_css(".export")
    expect(page).to have_css(".extra-files")
    expect(page).to have_css(".theme-settings")
    expect(page).to have_no_css(".system-theme-info")

    # Since we're only testing the one theme, we can stub the system? method
    # for every theme to return true.
    # This avoids needing to update the theme field data to point to a different theme id.
    allow_any_instance_of(Theme).to receive(:system?).and_return(true)

    theme_page.visit(theme)
    expect(page).to have_css(".system-theme-info")
    expect(page).to have_no_css(".created-by")
    expect(page).to have_no_css(".export")
    expect(page).to have_no_css(".extra-files")
    expect(page).to have_css(".theme-settings")
  end

  # parity: themes.edit.extra-files
  it "shows both JS and SCSS extra files with canonical paths" do
    theme.set_field(
      target: :extra_js,
      name: "discourse/api-initializers/canvas.js",
      value: "console.log('extra js')",
    )
    theme.set_field(target: :extra_scss, name: "properties", value: ".custom { color: red; }")
    theme.save!

    theme_page.visit(theme)

    extra_files = find(".extra-files")
    extra_files.find("summary").click

    expect(extra_files).to have_content("javascripts/discourse/api-initializers/canvas.js")
    expect(extra_files).to have_content("stylesheets/properties.scss")
  end

  describe "when editing theme translations" do
    # parity: themes.translations
    it "allows admins to edit and save theme translations" do
      theme.set_field(
        target: :translations,
        name: "en",
        value: { en: { group: { hello: "Hello there!" } } }.deep_stringify_keys.to_yaml,
      )

      theme.save!

      theme_page.visit(theme)

      theme_translations_settings_editor =
        PageObjects::Components::AdminThemeTranslationsSettingsEditor.new

      theme_translations_settings_editor.fill_in("Hello World")
      theme_translations_settings_editor.save

      theme_page.visit(theme)

      expect(theme_translations_settings_editor.get_input_value).to have_content("Hello World")
    end

    # parity: themes.translations
    it "allows admins to edit and save theme translations in other languages" do
      theme.set_field(
        target: :translations,
        name: "en",
        value: { en: { group: { hello: "Hello there!" } } }.deep_stringify_keys.to_yaml,
      )
      theme.set_field(
        target: :translations,
        name: "fr",
        value: { fr: { group: { hello: "Bonjour!" } } }.deep_stringify_keys.to_yaml,
      )
      theme.save!

      theme_page.visit(theme)

      theme_translations_settings_editor =
        PageObjects::Components::AdminThemeTranslationsSettingsEditor.new
      expect(theme_translations_settings_editor.get_input_value).to have_content("Hello there!")

      theme_translations_picker = PageObjects::Components::SelectKit.new(".translation-selector")
      theme_translations_picker.select_row_by_value("fr")

      expect(page).to have_css(".translations")

      expect(theme_translations_settings_editor.get_input_value).to have_content("Bonjour!")

      theme_translations_settings_editor.fill_in("Hello World in French")
      theme_translations_settings_editor.save
    end

    # parity: themes.translations
    it "uses translations matching the current user's locale" do
      SiteSetting.allowed_user_locales = "all"
      SiteSetting.set_locale_from_accept_language_header = true
      SiteSetting.default_locale = "fr"

      theme.set_field(
        target: :translations,
        name: "en",
        value: { en: { group: { hello: "Hello there!" } } }.deep_stringify_keys.to_yaml,
      )
      theme.set_field(
        target: :translations,
        name: "fr",
        value: { fr: { group: { hello: "Bonjour!" } } }.deep_stringify_keys.to_yaml,
      )
      theme.save!

      theme_page.visit(theme)

      theme_translations_settings_editor =
        PageObjects::Components::AdminThemeTranslationsSettingsEditor.new

      expect(theme_translations_settings_editor.get_input_value).to have_content("Hello there!")

      theme_translations_picker = PageObjects::Components::SelectKit.new(".translation-selector")

      expect(theme_translations_picker.component).to have_content("English")
    end
  end

  describe "when editing a theme's included components" do
    fab!(:component) { Fabricate(:theme, component: true, name: "Cool component 145") }

    # parity: themes.show.included-components
    it "can save the included components" do
      theme_page.visit(theme.id)
      theme_page.included_components_selector.expand
      theme_page.included_components_selector.select_row_by_index(0)
      theme_page.included_components_selector.collapse
      theme_page.relative_themes_save_button.click
      expect(theme_page).to have_reset_button_for_setting(".included-components-setting")
      expect(ChildTheme.exists?(parent_theme_id: theme.id, child_theme_id: component.id)).to eq(
        true,
      )
    end
  end

  context "when visiting a component's page" do
    fab!(:component) { Fabricate(:theme, component: true, name: "Cool component 493") }

    # parity: themes.components.show
    it "links back to components and lets the admin select all themes" do
      visit("/admin/customize/themes/#{component.id}")
      expect(theme_page).to have_back_button_to_components_page

      expect(page.find(".relative-theme-selector .formatted-selection").text).to eq(
        I18n.t("js.select_kit.default_header_text"),
      )
      theme_page.click_add_all_themes_button
      expect(page.find(".relative-theme-selector .formatted-selection").text).to eq(
        "Concord, #{theme.name}, Foundation, Horizon",
      )
    end

    describe "when leaving the page" do
      let(:unassigned_warning) { I18n.t("admin_js.admin.customize.theme.unsaved_parent_themes") }

      # parity: themes.components.show.leave-warning
      it "lets admins open code for an unassigned component but warns before leaving it" do
        theme_page.visit(component)
        theme_page.click_edit_code
        expect(page).to have_current_path(
          "/admin/customize/themes/#{component.id}/common/scss/edit",
        )
        expect(dialog).to be_closed

        page.go_back
        expect(page).to have_current_path("/admin/customize/themes/#{component.id}")
        expect(theme_page).to have_back_button_to_components_page

        theme_page.click_back_to_components
        expect(dialog).to have_content(unassigned_warning)

        dialog.click_no
        expect(page).to have_current_path("/admin/customize/themes/#{component.id}")
        expect(page).to have_css(".parent-themes-setting .select-kit-header:focus")

        theme_page.click_back_to_components
        expect(dialog).to have_content(unassigned_warning)

        dialog.click_yes
        expect(page).to have_current_path("/admin/config/customize/components")
      end

      # parity: themes.components.show.leave-warning
      it "lets admins leave an assigned component and leave again after saving an empty selection" do
        theme.add_relative_theme!(:child, component)

        theme_page.visit(component)
        theme_page.click_back_to_components
        expect(page).to have_current_path("/admin/config/customize/components")
        expect(dialog).to be_closed

        page.go_back
        expect(page).to have_current_path("/admin/customize/themes/#{component.id}")
        expect(theme_page).to have_back_button_to_components_page

        theme_page.parent_themes_selector.expand
        theme_page.parent_themes_selector.unselect_by_name(theme.name)
        theme_page.parent_themes_selector.collapse
        find(".parent-themes-setting .setting-controls .btn-success").click
        expect(page).to have_no_css(".parent-themes-setting .setting-controls .btn-success")
        expect(component.reload.parent_themes).to be_empty

        theme_page.click_back_to_components

        expect(page).to have_current_path("/admin/config/customize/components")
        expect(dialog).to be_closed
      end

      # parity: themes.components.show.leave-warning
      it "doesn't warn when the component is disabled" do
        component.update!(enabled: false)

        theme_page.visit(component)
        theme_page.click_back_to_components

        expect(page).to have_current_path("/admin/config/customize/components")
        expect(dialog).to be_closed
      end

      context "with unsaved setting changes" do
        let(:unsaved_warning) { I18n.t("admin_js.admin.customize.theme.unsaved_changes_alert") }

        before do
          theme.add_relative_theme!(:child, component)
          component.set_field(target: :settings, name: "yaml", value: "greeting: hello")
          component.save!
        end

        # parity: themes.components.show.leave-warning
        it "lets the admin keep editing or leave and discard unsaved changes" do
          theme_page.visit(component).fill_in_setting("greeting", "howdy")
          theme_page.click_back_to_components
          expect(dialog).to have_content(unsaved_warning)

          dialog.click_no
          expect(page).to have_current_path("/admin/customize/themes/#{component.id}")
          expect(theme_page).to have_setting_value("greeting", "howdy")

          theme_page.click_back_to_components
          expect(dialog).to have_content(unsaved_warning)

          dialog.click_danger
          expect(page).to have_current_path("/admin/config/customize/components")

          page.go_back
          expect(theme_page).to have_setting_value("greeting", "hello")
        end
      end

      # parity: themes.components.show.leave-warning
      it "warns about an unsaved theme selection instead of the component being unused" do
        theme_page.visit(component)
        theme_page.parent_themes_selector.expand
        theme_page.parent_themes_selector.select_row_by_index(0)
        theme_page.parent_themes_selector.collapse
        theme_page.click_back_to_components

        expect(dialog).to have_content(
          I18n.t("admin_js.admin.customize.theme.unsaved_changes_alert"),
        )
      end

      # parity: themes.components.show.leave-warning
      it "doesn't warn after deleting the component" do
        theme_page.visit(component)
        theme_page.click_delete_button_and_confirm

        expect(page).to have_current_path("/admin/config/customize/themes")
        expect(dialog).to be_closed
      end
    end
  end

  describe "changing theme source" do
    fab!(:git_theme) do
      theme = Fabricate(:theme, name: "Git Theme")
      theme.remote_theme =
        RemoteTheme.create!(
          remote_url: "https://github.com/discourse/example-theme.git",
          branch: "main",
          local_version: "abc123",
          remote_version: "abc123",
          commits_behind: 0,
        )
      theme.save!
      theme
    end

    # parity: themes.show.change-source
    it "opens the change source modal with pre-filled values, and allows submitting" do
      # Stub the git fetch so the update succeeds without hitting a real remote.
      allow_any_instance_of(RemoteTheme).to receive(:update_from_remote) do |remote_theme|
        remote_theme.save!
      end

      new_url = "https://github.com/discourse/some-other-theme.git"

      theme_page.visit(git_theme)
      find("button", text: I18n.t("admin_js.admin.customize.theme.change_source.button")).click

      expect(page).to have_css(".admin-change-theme-source-modal")
      expect(find(".admin-change-theme-source-modal input.repo-url").value).to eq(
        "https://github.com/discourse/example-theme.git",
      )
      expect(find(".admin-change-theme-source-modal input.branch").value).to eq("main")

      find(".admin-change-theme-source-modal input.repo-url").fill_in(with: new_url)
      find(".admin-change-theme-source-modal button.btn-primary").click

      expect(page).to have_no_css(".admin-change-theme-source-modal")
      expect(git_theme.reload.remote_theme.remote_url).to eq(new_url)
    end
  end

  describe "editing an icon type theme setting" do
    let(:icon_picker) do
      PageObjects::Components::DIconGridPicker.new(".setting[data-setting='icon_setting']")
    end

    before do
      SiteSetting.svg_icon_subset = "gamepad"

      theme.set_field(
        target: :settings,
        name: "yaml",
        value: "icon_setting:\n  type: icon\n  default: heart\n",
      )
      theme.save!
    end

    # parity: themes.settings.icon
    it "allows admin to pick an icon from the dropdown and save it" do
      theme_page.visit(theme)

      expect(icon_picker).to have_selected_icon("heart")

      icon_picker.expand
      icon_picker.filter("gamepad")
      icon_picker.select_icon("gamepad")

      find(".setting[data-setting='icon_setting'] .setting-controls .btn-success").click

      expect(page).to have_no_css(
        ".setting[data-setting='icon_setting'] .setting-controls .btn-success",
      )
      expect(theme.reload.settings[:icon_setting].value).to eq("gamepad")
    end
  end

  describe "editing theme site settings" do
    # parity: themes.pbc.theme-site-settings-link
    it "links to the theme site settings list from the theme" do
      theme_page.visit(theme.id)

      expect(page).to have_css(
        ".control-unit a[href='/admin/config/customize/theme-site-settings']",
      )
    end

    # parity: themes.theme-site-settings.edit
    it "shows all themeable site settings and allows editing values" do
      theme_page.visit(theme.id)
      SiteSetting.themeable_site_settings.each do |setting_name|
        expect(theme_page).to have_theme_site_setting(setting_name)
      end
      theme_page.toggle_theme_site_setting("enable_welcome_banner")
      expect(theme_page).to have_overridden_theme_site_setting("enable_welcome_banner")
      expect(page).to have_content(
        I18n.t("admin_js.admin.customize.theme.theme_site_setting_saved"),
      )
      expect(
        ThemeSiteSetting.exists?(theme: theme, name: "enable_welcome_banner", value: "f"),
      ).to be_truthy
    end

    # parity: themes.theme-site-settings.reset
    it "allows resetting themeable site setting values back to site setting default" do
      Fabricate(
        :theme_site_setting_with_service,
        theme: theme,
        name: "enable_welcome_banner",
        value: false,
      )
      theme_page.visit(theme.id)
      expect(theme_page).to have_overridden_theme_site_setting("enable_welcome_banner")
      theme_page.reset_overridden_theme_site_setting("enable_welcome_banner")
      expect(page).to have_content(
        I18n.t("admin_js.admin.customize.theme.theme_site_setting_saved"),
      )
      expect(
        ThemeSiteSetting.exists?(theme: theme, name: "enable_welcome_banner", value: "f"),
      ).to be_falsey
    end

    # parity: themes.theme-site-settings.edit
    it "does not show the overridden indicator if the theme site setting value in the DB is the same as the default" do
      Fabricate(
        :theme_site_setting_with_service,
        theme: theme,
        name: "enable_welcome_banner",
        value: true,
      )
      theme_page.visit(theme.id)
      expect(theme_page).to have_theme_site_setting("enable_welcome_banner")
      expect(theme_page).to have_no_overridden_theme_site_setting("enable_welcome_banner")
    end

    # parity: themes.theme-site-settings.live
    it "alters the UI via MessageBus when a theme site setting changes" do
      SiteSetting.refresh!(refresh_site_settings: false, refresh_theme_site_settings: true)
      banner = PageObjects::Components::WelcomeBanner.new
      other_user = Fabricate(:user)
      other_user.user_option.update!(theme_ids: [theme.id])

      # `Theme.user_theme_ids` is cached across examples; a stale entry makes
      # the user resolve the wrong theme.
      Theme.clear_cache!

      sign_in(other_user)
      visit("/")
      expect(banner).to be_visible

      # A sanity check.
      expect(page).to have_css(
        "meta[name=discourse_theme_id][content='#{theme.id}']",
        visible: false,
      )

      # Wait for the `/client_settings` subscription's first poll to finish.
      try_until_success do
        expect(
          page.evaluate_script(
            "window.MessageBus.callbacks.find((c) => c.channel === '/client_settings')?.last_id ?? -1",
          ),
        ).to be >= 0
      end

      using_session(:admin) do
        sign_in(admin)
        theme_page.visit(theme.id)
        theme_page.toggle_theme_site_setting("enable_welcome_banner")
      end

      try_until_success(reason: "Relies on MessageBus updates") { expect(banner).to be_hidden }
    end
  end
end
