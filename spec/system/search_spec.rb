# frozen_string_literal: true

describe "Search" do
  with_select_controls(false)

  let(:search_page) { PageObjects::Pages::Search.new }
  fab!(:topic)
  fab!(:op) { Fabricate(:post, topic: topic) }
  fab!(:post) { Fabricate(:post, topic: topic, raw: "This is a test post in a test topic") }
  fab!(:topic2) { Fabricate(:topic, title: "Another test topic") }
  fab!(:post2) { Fabricate(:post, topic: topic2, raw: "This is another test post in a test topic") }

  let(:topic_bulk_actions_modal) { PageObjects::Modals::TopicBulkActions.new }
  let(:topic_list_header) { PageObjects::Components::TopicListHeader.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  describe "when using full page search on mobile" do
    before do
      SearchIndexer.enable
      SearchIndexer.index(topic, force: true)
      SearchIndexer.index(topic2, force: true)
      Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
    end

    after { SearchIndexer.disable }

    it "handles search term cleaning and ordering for aliases" do
      # we need to be logged in for last read to show up
      sign_in(post.user)
      TopicUser.update_last_read(post.user, post.topic.id, 1, 1, 0)

      visit("/search?q=test%20r")

      expect(search_page.search_input.value).to eq("test")
      # read sort order is set to 5
      expect(search_page.sort_order.value).to eq("5")

      visit("/search?q=test%20l")

      expect(search_page.search_input.value).to eq("test")
      # latest sort order is set to 1
      expect(search_page.sort_order.value).to eq("1")
    end

    it "works and clears search page state", mobile: true do
      visit("/search")

      search_page.type_in_search("test")
      search_page.click_search_button

      expect(search_page).to have_search_result
      expect(search_page).to have_result_count

      click_logo
      expect(page).to have_current_path("/")
      expect(search_page).to be_not_active

      page.go_back
      # ensure results are still there when using browser's history
      expect(search_page).to have_search_result

      click_logo
      expect(page).to have_current_path("/")

      search_page.click_search_icon

      expect(search_page).to have_no_search_result
      expect(search_page).to have_no_result_count
    end

    it "navigates search results using J/K keys" do
      visit("/search")

      search_page.type_in_search("test")
      search_page.click_search_button

      expect(search_page).to have_search_result

      results = all(".fps-result")

      page.send_keys("j")
      expect(results.first["class"]).to include("selected")

      page.send_keys("j")
      expect(results.last["class"]).to include("selected")

      page.send_keys("k")
      expect(results.first["class"]).to include("selected")
    end
  end

  describe "when using full page search on desktop" do
    before do
      SearchIndexer.enable
      SearchIndexer.index(topic, force: true)
      SiteSetting.rate_limit_search_anon_user_per_minute = 1
      RateLimiter.enable
      Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
    end

    after { SearchIndexer.disable }

    it "rate limits searches for anonymous users" do
      visit("/search?expanded=true")

      search_page.type_in_search("first")
      search_page.click_search_button
      expect(search_page).to have_no_css(".search-container .spinner")

      search_page.clear_search_input
      search_page.type_in_search("second")
      search_page.click_search_button

      expect(search_page).to have_warning_message
    end

    it "lets the user type a full year into the posted date filter" do
      visit("/search?expanded=true")

      # Day and month share a value so the result is the same in every locale's segment order.
      search_page.type_post_date("03032025")

      expect(search_page).to have_post_date("2025-03-03")
    end
  end

  describe "when going back to a non-Posts tab" do
    before do
      SearchIndexer.enable
      SearchIndexer.index(topic, force: true)
      SearchIndexer.index(topic2, force: true)
      Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)
    end

    after { SearchIndexer.disable }

    it "finds the category again when going back from a category result" do
      category = Fabricate(:category, name: "Test Search")

      visit("/search")
      search_page.type_in_search("test")
      search_page.click_search_button
      expect(search_page).to have_search_result

      search_page.click_search_type("categories_tags")
      expect(page).to have_current_path("/search?q=test&search_type=categories_tags")
      expect(search_page).to have_active_search_type("categories_tags")

      search_page.click_category_result(category.name)
      expect(page).to have_current_path(category.url)

      page.go_back
      expect(page).to have_current_path("/search?q=test&search_type=categories_tags")
      expect(search_page).to have_active_search_type("categories_tags")
      expect(search_page).to have_category_result(category.name)
    end

    it "finds the user again when going back to the Users tab" do
      user = Fabricate(:user, username: "testsearcher")
      sign_in(post.user)

      visit("/search")
      search_page.type_in_search("test")
      search_page.click_search_button
      expect(search_page).to have_search_result

      search_page.click_search_type("users")
      expect(page).to have_current_path("/search?q=test&search_type=users")
      expect(search_page).to have_active_search_type("users")
      expect(search_page).to have_user_result(user.username)

      click_logo
      expect(page).to have_current_path("/")

      page.go_back
      expect(page).to have_current_path("/search?q=test&search_type=users")
      expect(search_page).to have_active_search_type("users")
      expect(search_page).to have_user_result(user.username)
    end
  end
end
