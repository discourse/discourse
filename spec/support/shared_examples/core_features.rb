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
    if logo.link_visible?
      href = find(PageObjects::Components::Logo::LINK_SELECTOR)[:href]
      if href.present?
        current = URI.parse(page.current_url)
        target = URI.join(current, href)
        if target.scheme == current.scheme && target.host == current.host &&
             target.port == current.port && ["", "/"].include?(target.path)
          logo.click
          return
        end
      end
    end
    visit("/")
  rescue URI::InvalidURIError
    visit("/")
  end

  read_topics = (skip_examples & %i[topics topics:read]).empty?
  reply_to_topic = (skip_examples & %i[topics topics:reply]).empty?
  create_topic = (skip_examples & %i[topics topics:create]).empty?
  like_post = skip_examples.exclude?(:likes)
  test_login = skip_examples.exclude?(:login)
  test_profile = skip_examples.exclude?(:profile)
  topic_actions = read_topics || like_post || reply_to_topic
  has_logged_in_steps = test_profile || topic_actions || create_topic

  fab!(:profile_user, :user) if test_profile

  let(:login_form) { PageObjects::Pages::Login.new } if test_login
  let(:user_menu) { PageObjects::Components::UserMenu.new } if test_profile

  example_title =
    if test_login || has_logged_in_steps
      "supports core features as a guest and while logged in"
    else
      "loads the expected plugin scripts as a guest"
    end

  it example_title do
    UserStat.where(user_id: profile_user.id).update_all(post_count: 1) if test_profile

    enabled_plugins = Discourse.plugins.filter(&:enabled?)

    visit("/")
    expect(page).to have_css("div.discourse-root", visible: :all) # Themes might hide it
    expect(page).to have_css("header .login-button", visible: true) if test_login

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

    if test_profile
      visit("/u/#{profile_user.username}/summary")
      expect(page).to have_content(profile_user.name)
      expect(page).to have_content("Activity")
    end

    if test_login
      active_user.activate
      expect(page).to have_css("header .login-button", visible: true)
      login_form.open_from_header
      login_form.fill(username: active_user.username, password: "secure_password").click_login
      expect(page).to have_css(".current-user", visible: true)
    elsif has_logged_in_steps
      sign_in(active_user)
      visit(test_profile ? "/u/#{profile_user.username}/summary" : "/")
    end

    if test_profile
      expect(page).to have_current_path("/u/#{profile_user.username}/summary")
      expect(page).to have_content(profile_user.name)
      expect(page).to have_css(
        ".compose-pm[aria-label='#{I18n.t("js.user.private_message_user", username: profile_user.username)}']",
      )

      user_menu.open.click_profile_tab.click_summary
      expect(page).to have_current_path("/u/#{active_user.username}/summary")
      expect(page).to have_content(active_user.name)
      expect(page).to have_content("Preferences")
    end

    if topic_actions
      visit("/") if test_profile || read_topics

      if read_topics
        expect(topic_list).to have_topics(count: 4)
        sidebar.find_section("categories").click_link(category.name)
        expect(topic_list).to have_topics(count: 3)
        return_home
        expect(topic_list).to have_topics(count: 4)
      end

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
        expect(topic_page).to have_post_content(
          post_number: 2,
          content: "This is a long enough reply.",
        )
      end
    end

    if create_topic
      if topic_actions
        return_home
      elsif test_profile
        visit("/")
      end

      find("#create-topic", visible: true).click
      composer.fill_title("This is a new topic")
      composer.fill_content("This is a long enough sentence.")
      expect(page).to have_css(".d-editor-preview p", visible: true)
      within(".save-or-cancel") { click_button("Create Topic") }
      expect(topic_page).to have_topic_title("This is a new topic")
      expect(topic_page).to have_post_content(
        post_number: 1,
        content: "This is a long enough sentence.",
      )
    end
  end

  quick_search = (skip_examples & %i[search search:quick_search]).empty?
  full_page_search = (skip_examples & %i[search search:full_page]).empty?
  search_types = [("the full page" if full_page_search), ("quick search" if quick_search)].compact

  if search_types.any?
    describe "Search" do
      let(:search_page) { PageObjects::Pages::Search.new }

      def run_search(full_page:, quick:)
        visit(full_page ? "/search" : "/")

        if full_page
          search_page.type_in_search(topics.first.title)
          search_page.click_search_button
          expect(search_page).to have_search_result
        end

        if quick
          return_home if full_page
          search_page.click_search_icon
          search_page.type_in_search_menu(topics.first.title)
          search_page.click_search_menu_link
          expect(search_page).to have_topic_title_for_first_search_result(topics.first.title)
        end
      end

      it "searches using #{search_types.to_sentence} while logged out and logged in" do
        with_search_indexer_enabled { topics.each { SearchIndexer.index(it, force: true) } }
        if quick_search
          Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
        end

        run_search(full_page: full_page_search, quick: quick_search)
        sign_in(active_user)
        run_search(full_page: full_page_search, quick: quick_search)
      end
    end
  end
end
