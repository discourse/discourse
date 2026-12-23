# frozen_string_literal: true

RSpec.shared_examples_for "having working core features" do |skip_examples: []|
  fab!(:category) { Fabricate(:category, name: "General") }
  fab!(:topics) { Fabricate.times(3, :topic_with_op, category:) }
  fab!(:topic)
  fab!(:active_user) { Fabricate(:active_user, password: "secure_password") }

  let(:composer) { PageObjects::Components::Composer.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  def return_home
    logo = PageObjects::Components::Logo.new
    logo.link_visible? ? logo.click : visit("/")
  end

  check_login = skip_examples.exclude?(:login)
  read_topics = (skip_examples & %i[topics topics:read]).empty?
  reply_to_topic = (skip_examples & %i[topics topics:reply]).empty?
  create_topic = (skip_examples & %i[topics topics:create]).empty?
  like_post = skip_examples.exclude?(:likes)
  check_profile = skip_examples.exclude?(:profile)
  quick_search = (skip_examples & %i[search search:quick_search]).empty?
  full_page_search = (skip_examples & %i[search search:full_page]).empty?
  search_types = [("the full page" if full_page_search), ("quick search" if quick_search)].compact

  fab!(:user) if check_profile
  let(:login_form) { PageObjects::Pages::Login.new } if check_login
  let(:user_menu) { PageObjects::Components::UserMenu.new } if check_profile
  let(:search_page) { PageObjects::Pages::Search.new } if search_types.any?

  has_logged_in_checks =
    read_topics || like_post || reply_to_topic || create_topic || search_types.any? || check_profile

  it "works across core features as a guest and while logged in" do
    UserStat.update_all(post_count: 1) if check_profile
    EmailToken.confirm(Fabricate(:email_token, user: active_user).token) if check_login

    if search_types.any?
      SearchIndexer.enable
      topics.each { SearchIndexer.index(it, force: true) }
      SearchIndexer.disable
      Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
    end

    enabled_plugins = Discourse.plugins.filter(&:enabled?)

    # Guest flow
    visit("/")
    expect(page).to have_css("div.discourse-root", visible: :all) # Themes might hide it

    plugin_script_tags =
      page
        .all(
          "script[data-plugin-name], link[rel=modulepreload][data-plugin-name]",
          visible: :all,
          minimum: 0,
        )
        .map { |tag| tag["data-plugin-name"] }

    enabled_plugins.each do |plugin|
      if plugin.js_asset_exists?
        expect(plugin_script_tags).to include(plugin.name)
      else
        expect(plugin_script_tags).not_to include(plugin.name)
      end
    end

    if read_topics
      expect(topic_list).to have_topics(count: 4)
      sidebar.find_section("categories").click_link(category.name)
      expect(topic_list).to have_topics(count: 3)

      return_home
      expect(topic_list).to have_topics(count: 4)
      click_on(topics.first.title)
      expect(topic_page).to have_topic_title(topics.first.title)
      expect(page).to have_content(topics.first.first_post.raw)
    end

    if quick_search
      return_home if read_topics
      search_page.click_search_icon
      search_page.type_in_search_menu(topics.first.title)
      search_page.click_search_menu_link
      expect(search_page).to have_topic_title_for_first_search_result(topics.first.title)
      if full_page_search
        find(".search-menu .show-advanced-search").click
        expect(search_page).to have_search_result
      end
    elsif full_page_search
      visit("/search")
      search_page.type_in_search(topics.first.title)
      search_page.click_search_button
      expect(search_page).to have_search_result
    end

    if check_profile
      visit("/u/#{user.username}/summary")
      expect(page).to have_content(user.name)
      expect(page).to have_content("Activity")
    end

    # Login transition
    if check_login
      return_home if read_topics || search_types.any? || check_profile
      expect(page).to have_css("header .login-button", visible: true)
      login_form.open_from_header
      login_form.fill(username: active_user.username, password: "secure_password").click_login
      expect(page).to have_css(".current-user", visible: true)
    elsif has_logged_in_checks
      sign_in(active_user)
      visit("/")
    end

    # Logged-in flow
    if has_logged_in_checks
      if read_topics
        expect(topic_list).to have_topics(count: 4)
        sidebar.find_section("categories").click_link(category.name)
        expect(topic_list).to have_topics(count: 3)
        return_home
        expect(topic_list).to have_topics(count: 4)
      end

      if read_topics || like_post || reply_to_topic
        click_on(topics.first.title)
        expect(topic_page).to have_topic_title(topics.first.title) if read_topics
        expect(page).to have_content(topics.first.first_post.raw) if read_topics || reply_to_topic

        if like_post
          first_post = topics.first.first_post
          topic_page.click_like_reaction_for(first_post)
          expect(topic_page).to have_like_count_for(first_post, 1)
        end

        if reply_to_topic
          within(".actions") { click_button("Reply") }
          composer.focus
          send_keys("This is a long enough reply.")
          expect(page).to have_css(".d-editor-preview p", visible: true)
          within(".save-or-cancel") { click_button("Reply") }
          expect(page).to have_content("This is a long enough reply.")
        end
      end

      if create_topic
        return_home if read_topics || like_post || reply_to_topic
        find("#create-topic", visible: true).click
        composer.fill_title("This is a new topic")
        composer.fill_content("This is a long enough sentence.")
        expect(page).to have_css(".d-editor-preview p", visible: true)
        within(".save-or-cancel") { click_button("Create Topic") }
        expect(page).to have_content("This is a new topic")
        expect(page).to have_content("This is a long enough sentence.")
      end

      if quick_search
        return_home if read_topics || like_post || reply_to_topic || create_topic
        search_page.click_search_icon
        search_page.type_in_search_menu(topics.first.title)
        search_page.click_search_menu_link
        expect(search_page).to have_topic_title_for_first_search_result(topics.first.title)
        if full_page_search
          find(".search-menu .show-advanced-search").click
          expect(search_page).to have_search_result
        end
      elsif full_page_search
        visit("/search")
        search_page.type_in_search(topics.first.title)
        search_page.click_search_button
        expect(search_page).to have_search_result
      end

      if check_profile
        visit("/u/#{user.username}/summary")
        expect(page).to have_content(user.name)
        expect(page).to have_css(
          ".compose-pm[aria-label='#{I18n.t("js.user.private_message_user", username: user.username)}']",
        )

        user_menu.open.click_profile_tab.click_summary
        expect(page).to have_current_path("/u/#{active_user.username}/summary")
        expect(page).to have_content(active_user.name)
        expect(page).to have_content("Preferences")
      end
    end
  end
end
