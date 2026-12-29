# frozen_string_literal: true

describe "Search | Shortcuts for variations of search input" do
  fab!(:current_user, :user)

  let(:welcome_banner) { PageObjects::Components::WelcomeBanner.new }
  let(:search_page) { PageObjects::Pages::Search.new }

  before { sign_in(current_user) }

  def expect_search_shortcut_to_toggle(input_id)
    send_keys("/")
    expect(search_page).to have_search_menu
    expect(page).to have_css("##{input_id}:focus")
    send_keys(:escape)
    expect(search_page).to have_no_search_menu_visible
  end

  context "when search_experience is search_field" do
    before do
      Fabricate(:theme_site_setting_with_service, name: "search_experience", value: "search_field")
    end

    context "when enable_welcome_banner is true" do
      before do
        Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: true)
      end

      it "opens search with the keyboard and moves its focus between the welcome banner and header on scroll" do
        visit("/")
        expect(welcome_banner).to be_visible
        expect_search_shortcut_to_toggle("welcome-banner-search-input")

        welcome_banner.open_search_menu
        expect(welcome_banner).to have_search_menu

        fake_scroll_down_long
        expect(search_page).to have_search_field
        expect(welcome_banner).to be_invisible
        expect(page).to have_css("#header-search-input:focus")
        expect(search_page).to have_header_search_menu
        expect(welcome_banner).to have_no_search_menu

        page.execute_script(
          "document.getElementById('welcome-banner-search-input').focus({ preventScroll: true })",
        )
        expect(page).to have_css("#header-search-input:focus")
        expect(welcome_banner).to have_no_search_menu

        page.scroll_to(0, 0)
        expect(search_page).to have_no_search_field
        expect(page).to have_css("#welcome-banner-search-input:focus")
        expect(welcome_banner).to have_search_menu

        send_keys(:escape)
        expect(search_page).to have_no_search_menu_visible
        page.scroll_to(0, 10_000)
        expect(search_page).to have_search_field
        expect(welcome_banner).to be_invisible
        expect_search_shortcut_to_toggle("header-search-input")
      end
    end

    context "when enable_welcome_banner is false" do
      before do
        Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
      end

      it "displays and focuses header search when / is pressed and hides it when Escape is pressed" do
        visit("/")
        expect(welcome_banner).to be_hidden
        expect_search_shortcut_to_toggle("header-search-input")
      end
    end
  end

  context "when search_experience is search_icon" do
    before do
      Fabricate(:theme_site_setting_with_service, name: "search_experience", value: "search_icon")
    end

    context "when enable_welcome_banner is true" do
      before do
        Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: true)
      end

      it "opens and closes keyboard search both in the welcome banner and after scrolling to the search icon" do
        visit("/")
        expect(welcome_banner).to be_visible
        expect_search_shortcut_to_toggle("welcome-banner-search-input")

        fake_scroll_down_long
        expect(search_page).to have_search_icon
        expect(welcome_banner).to be_invisible
        expect_search_shortcut_to_toggle("icon-search-input")
      end
    end

    context "when enable_welcome_banner is false" do
      before do
        Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
      end

      it "displays and focuses search icon search when / is pressed and hides it when Escape is pressed" do
        visit("/")
        expect(welcome_banner).to be_hidden
        expect_search_shortcut_to_toggle("icon-search-input")
      end

      # This search menu only shows within a topic, not in other pages on the site,
      # unlike header search which is always visible.
      context "when within a topic with 20+ posts" do
        fab!(:topic)
        fab!(:posts) { Fabricate.times(21, :post, topic: topic) }

        it "opens search on first press of /, and closes when Escape is pressed" do
          visit "/t/#{topic.slug}/#{topic.id}"
          expect_search_shortcut_to_toggle("icon-search-input")
        end
      end
    end
  end
end
