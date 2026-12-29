# frozen_string_literal: true

describe "Admin Color Palettes Config Area Page" do
  fab!(:admin) { Fabricate(:admin, locale: "en") }
  fab!(:palette) { Fabricate(:color_scheme, user_selectable: false, name: "A Test Palette") }
  fab!(:theme) { Fabricate(:theme, name: "Test Theme") }
  fab!(:user_selectable_palette) do
    Fabricate(:color_scheme, name: "User Selectable", user_selectable: true)
  end
  fab!(:theme_palette) { Fabricate(:color_scheme, name: "Theme Palette", theme: theme) }
  fab!(:regular_palette) do
    Fabricate(:color_scheme, name: "Regular Palette", user_selectable: false)
  end

  let(:foundation_scheme_a) do
    Fabricate(:color_scheme, name: "Foundation scheme a", theme: Theme.foundation_theme)
  end
  let(:foundation_scheme_b) do
    Fabricate(:color_scheme, name: "Foundation scheme b", theme: Theme.foundation_theme)
  end
  let(:horizon_scheme_a) do
    Fabricate(:color_scheme, name: "Horizon scheme a", theme: Theme.horizon_theme)
  end
  let(:horizon_scheme_b) do
    Fabricate(:color_scheme, name: "Horizon scheme b", theme: Theme.horizon_theme)
  end
  let(:custom_scheme_a) { Fabricate(:color_scheme, name: "Custom scheme a") }
  let(:custom_scheme_b) { Fabricate(:color_scheme, name: "Custom scheme b") }
  let(:selectable_foundation_scheme_a) do
    Fabricate(
      :color_scheme,
      name: "Selectable foundation scheme a",
      theme: Theme.foundation_theme,
      user_selectable: true,
    )
  end
  let(:selectable_foundation_scheme_b) do
    Fabricate(
      :color_scheme,
      name: "Selectable foundation scheme b",
      theme: Theme.foundation_theme,
      user_selectable: true,
    )
  end
  let(:selectable_horizon_theme_scheme_a) do
    Fabricate(
      :color_scheme,
      name: "Selectable horizon scheme a",
      theme: Theme.horizon_theme,
      user_selectable: true,
    )
  end
  let(:selectable_horizon_theme_scheme_b) do
    Fabricate(
      :color_scheme,
      name: "Selectable horizon scheme b",
      theme: Theme.horizon_theme,
      user_selectable: true,
    )
  end
  let(:selectable_custom_scheme_a) do
    Fabricate(:color_scheme, name: "Selectable custom scheme a", user_selectable: true)
  end
  let(:selectable_custom_scheme_b) do
    Fabricate(:color_scheme, name: "Selectable custom scheme b", user_selectable: true)
  end
  let(:default_light_scheme) { Fabricate(:color_scheme, name: "Default light") }
  let(:default_dark_scheme) { Fabricate(:color_scheme, name: "Default dark") }

  let(:config_area) { PageObjects::Pages::AdminColorPalettesConfigArea.new }
  let(:create_color_palette_modal) { PageObjects::Modals::CreateColorPalette.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before { sign_in(admin) }

  # parity: color-palettes.create
  # parity: color-palettes.create.from-custom
  it "can create new color palettes from built-in and custom bases" do
    config_area.visit

    config_area.create_button.click
    create_color_palette_modal.select_base("Grey Amber")
    create_color_palette_modal.create_button.click
    expect(page).to have_current_path(%r{/admin/config/colors/\d+})

    config_area.visit
    config_area.create_button.click
    create_color_palette_modal.select_base("A Test Palette")
    create_color_palette_modal.create_button.click

    expect(page).to have_current_path(%r{/admin/config/colors/\d+})
    expect(page).to have_no_css(".revert")
  end

  describe "filtering and managing color palette list items" do
    # parity: color-palettes.list.filter
    # parity: color-palettes.list.type-filter
    # parity: color-palettes.list.user-selectable
    # parity: color-palettes.list.theme-default
    it "filters palettes, shows details, marks user selectable, and sets theme defaults" do
      config_area.visit

      expect(page).to have_css("[data-palette-id='#{user_selectable_palette.id}']")
      expect(page).to have_css("[data-palette-id='#{theme_palette.id}']")
      expect(page).to have_css("[data-palette-id='#{regular_palette.id}']")

      within("[data-palette-id='#{user_selectable_palette.id}']") do
        expect(page).to have_css(".theme-card__badge.--selectable")
      end

      within("[data-palette-id='#{theme_palette.id}']") { expect(page).to have_link(theme.name) }

      palette_item = find("[data-palette-id='#{regular_palette.id}'] .color-palette__preview")
      expect(palette_item[:style]).to include("--primary--preview:")
      expect(palette_item[:style]).to include("--secondary--preview:")
      expect(palette_item[:style]).to include("--tertiary--preview:")

      expect(page).to have_css(".d-filter-controls__input")
      find(".d-filter-controls__input").fill_in(with: user_selectable_palette.name)
      expect(page).to have_css("[data-palette-id='#{user_selectable_palette.id}']")
      expect(page).to have_no_css("[data-palette-id='#{regular_palette.id}']")

      find(".d-filter-controls__input").fill_in(with: "")
      expect(page).to have_css("[data-palette-id='#{regular_palette.id}']")

      find(".d-filter-controls__input").fill_in(with: "bananas")
      expect(page).to have_css(".d-filter-controls__no-results")
      expect(page).to have_css("button", text: I18n.t("js.filter_controls.reset"))
      find("button", text: I18n.t("js.filter_controls.reset")).click
      expect(page).to have_css("[data-palette-id='#{regular_palette.id}']")

      filter_controls = PageObjects::Components::DFilterControls.new(".d-filter-controls")
      filter_controls.select_dropdown_value("user_selectable")
      expect(page).to have_css("[data-palette-id='#{user_selectable_palette.id}']")
      expect(page).to have_no_css("[data-palette-id='#{regular_palette.id}']")
      expect(page).to have_no_css(".color-palette:not([data-palette-id])")

      filter_controls.select_dropdown_value("all")
      expect(page).to have_css("[data-palette-id='#{regular_palette.id}']")

      within("[data-palette-id='#{regular_palette.id}']") { find(".btn-flat").click }
      expect(page).to have_css(".dropdown-menu")
      click_button(I18n.t("admin_js.admin.customize.colors.set_default_light"))
      within("[data-palette-id='#{regular_palette.id}']") do
        expect(page).to have_css(
          ".theme-card__badge.--default",
          text: I18n.t("admin_js.admin.customize.colors.default_light_badge.text"),
        )
      end

      within("[data-palette-id='#{regular_palette.id}']") { find(".btn-flat").click }
      expect(page).to have_css(".dropdown-menu")
      click_button(I18n.t("admin_js.admin.customize.colors.set_default_dark"))
      within("[data-palette-id='#{regular_palette.id}']") do
        expect(page).to have_css(
          ".theme-card__badge.--default",
          text: I18n.t("admin_js.admin.customize.colors.default_dark_badge.text"),
        )
      end

      within("[data-palette-id='#{regular_palette.id}']") { find(".btn-flat").click }
      expect(page).to have_css(".dropdown-menu")
      click_button(I18n.t("admin_js.admin.customize.theme.user_selectable_button_label"))
      within("[data-palette-id='#{regular_palette.id}']") do
        expect(page).to have_css(".theme-card__badge.--selectable")
      end
    end
  end

  describe "live preview functionality" do
    # parity: color-palettes.list.live-preview-toast
    it "shows a toast only when the admin cannot see live preview" do
      admin.user_option.update!(
        theme_ids: [Theme.find_default.id],
        color_scheme_id: -1,
        dark_scheme_id: -1,
      )

      config_area.visit

      within("[data-palette-id='#{regular_palette.id}']") { find(".btn-flat").click }
      expect(page).to have_css(".dropdown-menu")
      click_button(I18n.t("admin_js.admin.customize.colors.set_default_light"))
      within("[data-palette-id='#{regular_palette.id}']") do
        expect(page).to have_css(".theme-card__badge.--default")
      end
      expect(page).to have_no_css(".fk-d-default-toast.-success")

      custom_scheme = Fabricate(:color_scheme, name: "Custom Scheme", user_selectable: true)
      admin.user_option.update!(
        theme_ids: [Theme.find_default.id],
        color_scheme_id: custom_scheme.id,
      )

      config_area.visit

      within("[data-palette-id='#{user_selectable_palette.id}']") { find(".btn-flat").click }
      expect(page).to have_css(".dropdown-menu")
      click_button(I18n.t("admin_js.admin.customize.colors.set_default_light"))

      expected_message =
        I18n.t(
          "admin_js.admin.customize.colors.set_default_success",
          schemeName: user_selectable_palette.name,
          themeName: Theme.find_default.name,
        )
      expect(toasts).to have_success(expected_message)
    end
  end

  describe "sort" do
    before do
      ColorScheme.delete_all
      foundation_scheme_a
      foundation_scheme_b
      horizon_scheme_a
      horizon_scheme_b
      custom_scheme_a
      custom_scheme_b
      selectable_foundation_scheme_a
      selectable_foundation_scheme_b
      selectable_horizon_theme_scheme_a
      selectable_horizon_theme_scheme_b
      selectable_custom_scheme_a
      selectable_custom_scheme_b
      default_light_scheme
      default_dark_scheme
      Theme.horizon_theme.update!(
        color_scheme: default_light_scheme,
        dark_color_scheme: default_dark_scheme,
      )
    end

    # parity: color-palettes.list.sort
    it "sorts schemes by selectable, custom, current default theme, and name for horizon and foundation themes" do
      SiteSetting.default_theme_id = Theme.horizon_theme.id
      config_area.visit
      color_schemes = page.all(".color-palette__details h3").map(&:text)
      expect(color_schemes).to eq(
        [
          "Default light",
          "Default dark",
          "Selectable custom scheme a",
          "Selectable custom scheme b",
          "Selectable horizon scheme a",
          "Selectable horizon scheme b",
          "Selectable foundation scheme a",
          "Selectable foundation scheme b",
          "Custom scheme a",
          "Custom scheme b",
          "Horizon scheme a",
          "Horizon scheme b",
          "Foundation scheme a",
          "Foundation scheme b",
          I18n.t("admin_js.admin.customize.theme.default_light_scheme"),
        ],
      )

      SiteSetting.default_theme_id = Theme.foundation_theme.id
      config_area.visit
      color_schemes = page.all(".color-palette__details h3").map(&:text)
      expect(color_schemes).to eq(
        [
          I18n.t("admin_js.admin.customize.theme.default_light_scheme"),
          "Selectable custom scheme a",
          "Selectable custom scheme b",
          "Selectable foundation scheme a",
          "Selectable foundation scheme b",
          "Selectable horizon scheme a",
          "Selectable horizon scheme b",
          "Custom scheme a",
          "Custom scheme b",
          "Default dark",
          "Default light",
          "Foundation scheme a",
          "Foundation scheme b",
          "Horizon scheme a",
          "Horizon scheme b",
        ],
      )
    end
  end
end
