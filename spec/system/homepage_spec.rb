# frozen_string_literal: true

describe "Homepage" do
  fab!(:admin)
  fab!(:user)
  fab!(:topics) { Fabricate.times(5, :post).map(&:topic) }
  let(:discovery) { PageObjects::Pages::Discovery.new }
  fab!(:theme)
  let(:user_preferences_interface_page) { PageObjects::Pages::UserPreferencesInterface.new }

  before do
    # A workaround to avoid the global notice from interfering with the tests
    # It is coming from the ensure_login_hint.rb initializer and it gets
    # evaluated before the tests run (and it wrongly counts 0 admins defined)
    SiteSetting.global_notice = ""
  end

  it "shows a list of topics by default" do
    visit "/"
    expect(discovery.topic_list).to have_topics(count: 5)
  end

  it "allows users to pick their homepage" do
    sign_in user
    visit "/"

    expect(page).to have_css(
      ".navigation-container .latest.active",
      text: I18n.t("js.filters.latest.title"),
    )

    user_preferences_interface_page.visit(user)

    homepage_picker = PageObjects::Components::SelectKit.new("#home-selector")
    homepage_picker.expand
    homepage_picker.select_row_by_value(UserOption::HOMEPAGES.key("hot"))

    user_preferences_interface_page.save_changes

    visit "/"

    expect(page).to have_css(
      ".navigation-container .hot.active",
      text: I18n.t("js.filters.hot.title"),
    )
  end

  it "allows users to reset their homepage preference to the site default" do
    user.user_option.update!(homepage_id: UserOption::HOMEPAGES.key("hot"))
    SiteSetting.default_homepage = "categories"

    sign_in user
    visit "/"

    expect(page).to have_css(
      ".navigation-container .hot.active",
      text: I18n.t("js.filters.hot.title"),
    )

    user_preferences_interface_page.visit(user)

    homepage_picker = PageObjects::Components::SelectKit.new("#home-selector")
    homepage_picker.expand
    homepage_picker.select_row_by_value(-1)

    user_preferences_interface_page.save_changes

    visit "/"

    expect(page).to have_css(
      ".navigation-container .categories.active",
      text: I18n.t("js.filters.categories.title"),
    )
  end

  it "defaults to first top_menu item as anonymous homepage when default_homepage is not set" do
    SiteSetting.top_menu = "categories|latest|new"
    visit "/"

    expect(page).to have_css(
      ".navigation-container .categories.active",
      text: I18n.t("js.filters.categories.title"),
    )
  end

  it "uses default_homepage for both anonymous and logged-in users" do
    SiteSetting.default_homepage = "categories"
    visit "/"

    expect(page).to have_css(
      ".navigation-container .categories.active",
      text: I18n.t("js.filters.categories.title"),
    )

    sign_in user
    visit "/"

    expect(page).to have_css(
      ".navigation-container .categories.active",
      text: I18n.t("js.filters.categories.title"),
    )
  end

  it "diverges for a user-scoped homepage: logged-in users get it, anon falls back" do
    SiteSetting.top_menu = "latest|new|bookmarks|categories"
    SiteSetting.default_homepage = "bookmarks"

    visit "/"
    expect(page).to have_current_path("/")
    expect(page).to have_css(
      ".navigation-container .latest.active",
      text: I18n.t("js.filters.latest.title"),
    )

    sign_in user
    visit "/"
    expect(page).to have_current_path("/")
    expect(page).to have_css(
      ".navigation-container .bookmarks.active",
      text: I18n.t("js.filters.bookmarks.title"),
    )
  end

  it "renders an empty state when a user-scoped homepage has no content" do
    SiteSetting.top_menu = "latest|new|bookmarks|categories"
    SiteSetting.default_homepage = "bookmarks"

    sign_in user
    visit "/"

    expect(page).to have_current_path("/")
    expect(page).to have_css(
      ".navigation-container .bookmarks.active",
      text: I18n.t("js.filters.bookmarks.title"),
    )
    expect(discovery.topic_list).to have_no_topics
  end

  it "renders the homepage but highlights no nav tab when the homepage is not a top_menu item" do
    SiteSetting.top_menu = "latest|new|categories"
    SiteSetting.default_homepage = "top"

    visit "/"

    expect(page).to have_css(".list-container")
    expect(page).to have_no_css(".nav-item_top")
    expect(page).to have_no_css(".navigation-container .active")
  end

  shared_examples "a custom homepage" do
    it "shows the custom homepage component" do
      visit "/"

      expect(page).to have_css(".new-home", text: "Hi friends!")
      expect(page).to have_no_css(".list-container")

      find("#sidebar-section-content-community li:first-child").click
      expect(page).to have_css(".list-container")

      click_logo

      expect(page).to have_no_css(".list-container")
      # ensure clicking on logo brings user back to the custom homepage
      expect(page).to have_css(".new-home", text: "Hi friends!")
    end

    it "respects the user's homepage choice" do
      visit "/"

      expect(page).not_to have_css(".list-container")
      expect(page).to have_css(".new-home", text: "Hi friends!")

      sign_in user

      visit ""
      expect(page).to have_css(".new-home", text: "Hi friends!")

      user_preferences_interface_page.visit(user)

      homepage_picker = PageObjects::Components::SelectKit.new("#home-selector")
      homepage_picker.expand
      # user overrides theme custom homepage
      homepage_picker.select_row_by_value(UserOption::HOMEPAGES.key("hot"))
      user_preferences_interface_page.save_changes

      expect(user.user_option.homepage_id).to eq(UserOption::HOMEPAGES.key("hot"))

      click_logo

      expect(page).to have_css(
        ".navigation-container .hot.active",
        text: I18n.t("js.filters.hot.title"),
      )

      user_preferences_interface_page.visit(user)

      homepage_picker = PageObjects::Components::SelectKit.new("#home-selector")
      homepage_picker.expand
      # user selects theme custom homepage again
      homepage_picker.select_row_by_value(-1)
      user_preferences_interface_page.save_changes

      click_logo

      expect(page).to have_current_path("/")
      expect(page).to have_css(".new-home", text: "Hi friends!")
    end
  end

  context "when default theme uses a custom_homepage modifier" do
    before do
      theme.theme_modifier_set.custom_homepage = true
      theme.theme_modifier_set.save!
      theme.set_default!
    end

    it "shows empty state to regular users" do
      sign_in user
      visit "/"

      expect(page).to have_no_css(".list-container")
      expect(page).to have_no_css(".alert-info")
    end

    it "shows empty state and notice to admins" do
      sign_in admin
      visit "/"

      expect(page).to have_no_css(".list-container")
      expect(page).to have_css(".alert-info")
    end

    context "when the theme adds content to the [custom-homepage] connector" do
      let!(:basic_html_field) do
        Fabricate(
          :theme_field,
          theme: theme,
          type_id: ThemeField.types[:js],
          target_id: Theme.targets[:extra_js],
          name: "discourse/api-initializers/theme-initializer.gjs",
          value: <<~GJS,
            import { apiInitializer } from "discourse/lib/api";

            export default apiInitializer((api) => {
              api.renderInOutlet(
                "custom-homepage",
                <template>
                  <div class="new-home">Hi friends!</div>
                </template>
              );
            });
          GJS
        )
      end

      include_examples "a custom homepage"
    end

    context "when a theme component adds content to the [custom-homepage] connector" do
      let!(:component) { Fabricate(:theme, component: true) }
      let!(:component_html_field) do
        Fabricate(
          :theme_field,
          theme: component,
          type_id: ThemeField.types[:js],
          target_id: Theme.targets[:extra_js],
          name: "discourse/api-initializers/theme-initializer.gjs",
          value: <<~GJS,
            import { apiInitializer } from "discourse/lib/api";

            export default apiInitializer((api) => {
              api.renderInOutlet(
                "custom-homepage",
                <template>
                  <div class="new-home">Hi friends!</div>
                </template>
              );
            });
          GJS
        )
      end

      before { theme.add_relative_theme!(:child, component) }

      include_examples "a custom homepage"
    end
  end

  context "when a theme component uses the custom_homepage modifier" do
    let!(:component) { Fabricate(:theme, component: true) }
    let!(:component_html_field) do
      Fabricate(
        :theme_field,
        theme: component,
        type_id: ThemeField.types[:js],
        target_id: Theme.targets[:extra_js],
        name: "discourse/api-initializers/theme-initializer.gjs",
        value: <<~GJS,
          import { apiInitializer } from "discourse/lib/api";

          export default apiInitializer((api) => {
            api.renderInOutlet(
              "custom-homepage",
              <template>
                <div class="new-home">Hi friends!</div>
              </template>
            );
          });
        GJS
      )
    end

    before do
      component.theme_modifier_set.custom_homepage = true
      component.theme_modifier_set.save!
      theme.add_relative_theme!(:child, component)
      theme.set_default!
    end

    include_examples "a custom homepage"
  end
end
