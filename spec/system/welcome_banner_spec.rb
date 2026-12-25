# frozen_string_literal: true

describe "Welcome banner" do
  fab!(:current_user) { Fabricate(:user, seen_before: true) }
  let(:banner) { PageObjects::Components::WelcomeBanner.new }
  let(:search_page) { PageObjects::Pages::Search.new }

  context "when enabled" do
    before do
      Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: true)
    end

    it "shows appropriate titles for anonymous, returning, and new users" do
      visit "/"
      expect(banner).to be_visible
      expect(banner).to have_anonymous_title

      sign_in(current_user)
      visit "/"
      expect(banner).to have_logged_in_title(current_user.username)

      new_user = Fabricate(:user)
      sign_in(new_user)
      visit "/"
      expect(banner).to have_new_user_title(new_user.username)
    end

    context "with subheader translations" do
      after { I18n.reload! }

      it "shows subheader for logged in and anonymous members" do
        visit "/"
        expect(banner).to be_visible
        expect(banner).to have_no_subheader

        TranslationOverride.upsert!(
          "en",
          "js.welcome_banner.subheader.anonymous_members",
          "Something about us.",
        )
        visit "/"
        expect(banner).to have_anonymous_subheader

        TranslationOverride.upsert!(
          "en",
          "js.welcome_banner.subheader.logged_in_members",
          "We are so cool!",
        )
        sign_in(current_user)
        visit "/"
        expect(banner).to have_logged_in_subheader
      end

      it "hides subheader if active locale key is missing and fallback `en` translation is an empty string" do
        SiteSetting.default_locale = "uk"
        SiteSetting.allowed_user_locales = "all"
        TranslationOverride.upsert!(
          "uk",
          "js.welcome_banner.subheader.logged_in_members",
          "Ласкаво просимо",
        )
        sign_in(current_user)
        visit "/"
        expect(banner).to have_logged_in_subheader

        TranslationOverride.upsert!("en", "js.welcome_banner.subheader.logged_in_members", "")
        current_user.update!(locale: "en")
        sign_in(current_user)
        visit "/"
        expect(banner).to have_no_subheader
      end
    end

    it "hides welcome banner and shows header search on scroll for search_field and search_icon" do
      Fabricate(:topic)
      sign_in(current_user)

      Fabricate(:theme_site_setting_with_service, name: "search_experience", value: "search_field")
      visit "/"
      expect(banner).to be_visible
      expect(search_page).to have_no_search_field

      fake_scroll_down_long
      expect(banner).to be_invisible
      expect(search_page).to have_search_field

      page.scroll_to(0, 0)
      expect(banner).to be_visible
      expect(search_page).to have_no_search_field

      Fabricate(:theme_site_setting_with_service, name: "search_experience", value: "search_icon")
      visit "/"
      expect(banner).to be_visible
      expect(search_page).to have_no_search_icon

      fake_scroll_down_long
      expect(banner).to be_invisible
      expect(search_page).to have_search_icon

      page.scroll_to(0, 0)
      expect(banner).to be_visible
      expect(search_page).to have_no_search_icon
    end

    it "applies background image, text color, and location settings" do
      admin = Fabricate(:admin)
      bg_img = Fabricate(:image_upload, color: "cyan")
      red = "#ff0000"
      SiteSetting.welcome_banner_page_visibility = "all_pages"
      SiteSetting.welcome_banner_text_color = red
      SiteSetting.welcome_banner_location = "above_topic_content"

      visit "/"
      expect(banner).to be_visible
      expect(banner).to have_no_bg_img
      expect(banner).to have_no_custom_text_color(red)
      expect(banner).to be_above_topic_content

      SiteSetting.welcome_banner_image = bg_img
      SiteSetting.welcome_banner_location = "below_site_header"
      visit "/"
      expect(banner).to have_bg_img(bg_img.url)
      expect(banner).to have_custom_text_color(red)
      expect(banner).to be_below_site_header

      sign_in(admin)
      SiteSetting.welcome_banner_image = ""
      visit "/"
      expect(banner).to be_visible
      expect(banner).to have_no_bg_img

      SiteSetting.welcome_banner_image = bg_img
      visit "/"
      expect(banner).to have_bg_img(bg_img.url)
    end

    context "with interface page visibility setting" do
      fab!(:invite)

      it "respects all_pages visibility while hiding on auth and admin pages" do
        current_user.update!(admin: true)
        inactive_user_email_token = Fabricate(:email_token, user: Fabricate(:user, active: false))
        password_reset_email_token =
          current_user.email_tokens.create!(
            email: current_user.email,
            scope: EmailToken.scopes[:password_reset],
          )

        SiteSetting.welcome_banner_page_visibility = "all_pages"

        visit "/login"
        expect(banner).to be_hidden

        visit "/signup"
        expect(banner).to be_hidden

        visit "/invites/#{invite.invite_key}"
        expect(banner).to be_hidden

        visit "/u/activate-account/#{inactive_user_email_token}"
        expect(banner).to be_hidden

        sign_in(current_user)

        visit "/"
        expect(banner).to be_visible

        visit "/u/#{current_user.username}/preferences/emails"
        expect(banner).to be_visible

        visit "/my/messages"
        expect(banner).to be_visible

        visit "/u/password-reset/#{password_reset_email_token}"
        expect(banner).to be_hidden

        visit "/admin"
        expect(banner).to be_hidden

        visit "/admin/config/site-admin"
        expect(banner).to be_hidden

        visit "/admin/customize"
        expect(banner).to be_hidden
      end

      it "respects default, top_menu_pages, discovery, and homepage visibility modes" do
        topic = Fabricate(:topic)
        SiteSetting.remove_override!(:top_menu)

        sign_in(current_user)
        visit "/"
        expect(banner).to be_visible
        SiteSetting
          .top_menu
          .split("|")
          .each do |route|
            visit "/#{route}"
            expect(banner).to be_visible
          end
        visit "/tags"
        expect(banner).to be_hidden
        visit topic.relative_url
        expect(banner).to be_hidden

        current_user.update!(admin: true)
        SiteSetting.welcome_banner_page_visibility = "top_menu_pages"
        visit "/about"
        expect(banner).to be_hidden

        SiteSetting.welcome_banner_page_visibility = "discovery"
        visit "/filter?q=tag%3Ain-progress"
        expect(banner).to be_visible
        visit "/about"
        expect(banner).to be_hidden

        Capybara.reset_sessions!
        SiteSetting.welcome_banner_page_visibility = "homepage"
        visit "/"
        expect(banner).to be_visible

        sign_in(current_user)
        visit "/new"
        expect(banner).to be_hidden
      end
    end
  end

  context "when disabled" do
    before do
      Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
    end

    it "does not show the welcome banner for logged in and anonymous users" do
      visit "/"
      expect(banner).to be_hidden
      sign_in(current_user)
      visit "/"
      expect(banner).to be_hidden
    end
  end
end
