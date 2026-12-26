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

  read_topics = (skip_examples & %i[topics topics:read]).empty?
  reply_to_topic = (skip_examples & %i[topics topics:reply]).empty?
  create_topic = (skip_examples & %i[topics topics:create]).empty?
  like_post = skip_examples.exclude?(:likes)

  if skip_examples.exclude?(:login)
    let(:login_form) { PageObjects::Pages::Login.new }

    it "logs in from the visible header login button" do
      EmailToken.confirm(Fabricate(:email_token, user: active_user).token)

      visit("/")
      expect(page).to have_css("header .login-button", visible: true)
      login_form.open_from_header
      login_form.fill(username: active_user.username, password: "secure_password").click_login
      expect(page).to have_css(".current-user", visible: true)
    end
  end

  it(
    (
      if read_topics
        "loads the expected plugin scripts and browses topics as a guest"
      else
        "loads the expected plugin scripts as a guest"
      end
    ),
  ) do
    enabled_plugins = Discourse.plugins.filter(&:enabled?)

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
  end

  topic_actions = [
    ("browses topics" if read_topics),
    ("likes a post" if like_post),
    ("replies in a topic" if reply_to_topic),
  ].compact

  if topic_actions.any?
    it "#{topic_actions.to_sentence} while logged in" do
      sign_in(active_user)
      visit("/")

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
        expect(page).to have_content("This is a long enough reply.")
      end
    end
  end

  if create_topic
    it "creates a new topic from the topic list" do
      sign_in(active_user)
      visit("/")

      find("#create-topic", visible: true).click
      composer.fill_title("This is a new topic")
      composer.fill_content("This is a long enough sentence.")
      expect(page).to have_css(".d-editor-preview p", visible: true)
      within(".save-or-cancel") { click_button("Create Topic") }
      expect(page).to have_content("This is a new topic")
      expect(page).to have_content("This is a long enough sentence.")
    end
  end

  if skip_examples.exclude?(:profile)
    describe "User profile" do
      fab!(:user)
      let(:user_menu) { PageObjects::Components::UserMenu.new }

      before { UserStat.update_all(post_count: 1) }

      it "sees a user's profile and Activity tab while logged out" do
        visit("/u/#{user.username}/summary")
        expect(page).to have_content(user.name)
        expect(page).to have_content("Activity")
      end

      it "views another user's profile and then their own while logged in" do
        sign_in(active_user)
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

  quick_search = (skip_examples & %i[search search:quick_search]).empty?
  full_page_search = (skip_examples & %i[search search:full_page]).empty?
  search_types = [("the full page" if full_page_search), ("quick search" if quick_search)].compact

  if search_types.any?
    describe "Search" do
      let(:search_page) { PageObjects::Pages::Search.new }

      before do
        SearchIndexer.enable
        topics.each { SearchIndexer.index(it, force: true) }
        Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
      end

      after { SearchIndexer.disable }

      search_flow =
        proc do
          visit(full_page_search ? "/search" : "/")

          if full_page_search
            search_page.type_in_search(topics.first.title)
            search_page.click_search_button
            expect(search_page).to have_search_result
          end

          if quick_search
            return_home if full_page_search
            search_page.click_search_icon
            search_page.type_in_search_menu(topics.first.title)
            search_page.click_search_menu_link
            expect(search_page).to have_topic_title_for_first_search_result(topics.first.title)
          end
        end

      it "searches using #{search_types.to_sentence} while logged out", &search_flow

      context "while logged in" do
        before { sign_in(active_user) }

        it "searches using #{search_types.to_sentence}", &search_flow
      end
    end
  end
end
