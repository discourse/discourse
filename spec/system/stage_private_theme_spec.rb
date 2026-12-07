# frozen_string_literal: true

RSpec.describe "Stage a private theme" do
  fab!(:admin)

  let(:themes_page) { PageObjects::Pages::AdminCustomizeThemesConfigArea.new }
  let(:components_page) { PageObjects::Pages::AdminCustomizeComponentsConfigArea.new }
  let(:theme_page) { PageObjects::Pages::AdminCustomizeThemes.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:repository_url) { "git@github.com:discourse/private-theme.git" }

  before { sign_in(admin) }

  it "lets an admin stage a private theme before repository access is granted" do
    themes_page.visit
    install_modal = themes_page.click_install_button
    install_modal.choose_remote_repository(repository_url)

    expect(install_modal).to have_private_theme_actions_enabled

    install_modal.stage_private_theme

    expect(install_modal).to be_closed
    expect(theme_page).to have_incomplete_installation
    expect(theme_page).to have_back_button_to_themes_page
  end

  it "lets an admin stage a private component before repository access is granted" do
    components_page.visit
    install_modal = components_page.click_install_button
    install_modal.choose_remote_repository("git@github.com:discourse/private-component.git")

    expect(install_modal).to have_private_theme_actions_enabled

    install_modal.stage_private_theme

    expect(install_modal).to be_closed
    expect(theme_page).to have_incomplete_installation
    expect(theme_page).to have_back_button_to_components_page
  end

  it "lets an admin choose the type of the placeholder" do
    themes_page.visit
    install_modal = themes_page.click_install_button
    install_modal.choose_remote_repository("git@github.com:discourse/private-component.git")
    install_modal.select_placeholder_type("components")
    install_modal.stage_private_theme

    expect(install_modal).to be_closed
    expect(theme_page).to have_back_button_to_components_page
  end

  it "keeps installation unavailable when deploy key generation fails" do
    error_message = "Could not generate a deploy key"
    pattern = %r{/admin/themes/generate_key_pair\z}
    page.driver.with_browser_page do |browser_page|
      browser_page.route(
        pattern,
        ->(route, _request) do
          route.fulfill(
            status: 422,
            contentType: "application/json",
            body: { errors: [error_message] }.to_json,
          )
        end,
      )

      themes_page.visit
      install_modal = themes_page.click_install_button
      install_modal.choose_remote_repository(repository_url)

      expect(dialog).to have_content(error_message)
      dialog.click_ok
      expect(install_modal).to have_private_theme_actions_disabled
    ensure
      browser_page.unroute(pattern)
    end
  end

  it "shows a categorized error when finishing the installation fails" do
    private_theme = Fabricate(:theme, name: "private-theme")
    private_theme.remote_theme =
      RemoteTheme.create!(remote_url: repository_url, private_key: "private key")
    private_theme.save!

    allow_any_instance_of(ThemeStore::GitImporter).to receive(:import!).and_raise(
      RemoteTheme::ImportError.new(I18n.t("themes.import_error.git_authentication")),
    )

    theme_page.visit(private_theme)
    theme_page.finish_install

    expect(dialog).to have_content(I18n.t("themes.import_error.git_authentication"))
  end
end
