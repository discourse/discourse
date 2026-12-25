# frozen_string_literal: true

RSpec.describe "Dismissing New" do
  with_select_controls(false)

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

  let(:discovery) { PageObjects::Pages::Discovery.new }
  let(:topic_list_controls) { PageObjects::Components::TopicListControls.new }
  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:topic_view) { PageObjects::Components::TopicView.new }

  before { SiteSetting.enable_unified_new = true }

  describe "when a user has a new reply" do
    fab!(:topic) { Fabricate(:topic, user: user) }
    fab!(:post1) do
      # Keep the reply below the viewport so the observing session doesn't mark it as read.
      create_post(user: user, topic: topic, raw: "A paragraph in the first post.\n\n" * 50)
    end
    fab!(:post2) { create_post(topic: topic) }

    it "lets the user stop tracking replies across sessions" do
      sign_in(user)

      visit("/new?subset=replies")

      using_session(:tab_1) do
        sign_in(user)

        visit("/t/#{topic.id}")

        expect(topic_view).to have_tracking_status("tracking")
      end

      topic_list_controls.dismiss_new_and_stop_tracking

      using_session(:tab_1) do
        try_until_success(reason: "relies on MessageBus updates") do
          expect(topic_view).to have_tracking_status("regular")
        end
      end
    end

    context "when viewing a category's topic list" do
      fab!(:category, :category_with_definition)
      fab!(:subcategory) { Fabricate(:category_with_definition, parent_category: category) }
      fab!(:category_topic) { Fabricate(:topic, category: category, user: user) }
      fab!(:category_post1) { create_post(user: user, topic: category_topic) }
      fab!(:category_post2) { create_post(topic: category_topic) }
      fab!(:subcategory_topic) { Fabricate(:topic, category: subcategory, user: user) }
      fab!(:subcategory_post1) { create_post(user: user, topic: subcategory_topic) }
      fab!(:subcategory_post2) { create_post(topic: subcategory_topic) }

      it "lets the user dismiss replies for the category and subcategories" do
        sign_in(user)

        visit("/c/#{category.slug}/#{category.id}/l/new?subset=replies")

        expect(topic_list).to have_topics(count: 2)

        topic_list_controls.dismiss_new

        expect(topic_list).to have_no_topics
      end
    end
  end

  describe "when a user has a new topic" do
    fab!(:topic)

    it "lets the user dismiss the new topic across sessions" do
      tab_1 = open_new_window(:tab)
      switch_to_window(tab_1)
      sign_in(user)
      visit("/new?subset=topics")

      expect(topic_list_controls).to have_new(count: 1)

      tab_2 = open_new_window(:tab)
      switch_to_window(tab_2)
      sign_in(user)
      visit("/new?subset=topics")

      expect(topic_list_controls).to have_new(count: 1)

      switch_to_window(tab_1)
      topic_list_controls.dismiss_new

      expect(topic_list_controls).to have_new(count: 0)

      switch_to_window(tab_2)
      expect(topic_list_controls).to have_new(count: 0)
    end
  end

  describe "when a user has new topics and replies" do
    fab!(:new_topic) { Fabricate(:topic, user: user) }
    fab!(:post1) { create_post(user: user) }
    fab!(:post2) { create_post(topic: post1.topic) }

    it "lets the user dismiss topics and replies across sessions" do
      tab_1 = open_new_window(:tab)
      switch_to_window(tab_1)
      sign_in(user)
      visit("/new")

      expect(topic_list_controls).to have_new(count: 2)
      expect(topic_list).to have_topic(new_topic)
      expect(topic_list).to have_topic(post1.topic)

      tab_2 = open_new_window(:tab)
      switch_to_window(tab_2)
      sign_in(user)
      visit("/new")

      expect(topic_list_controls).to have_new(count: 2)

      switch_to_window(tab_1)
      topic_list_controls.dismiss_new

      expect(topic_list).to have_no_topics
      expect(topic_list_controls).to have_new(count: 0)

      switch_to_window(tab_2)
      expect(topic_list_controls).to have_new(count: 0)

      switch_to_window(tab_1)
      topic_list_controls.click_latest

      expect(topic_list_controls).to have_new(count: 0)
    end

    it "dismisses replies and topics subsets independently and supports stop tracking from the dropdown" do
      sign_in(user)

      visit("/new?subset=replies")

      expect(topic_list).to have_topic(post1.topic)

      topic_list_controls.dismiss_new

      expect(topic_list).to have_no_topics

      second_reply_post = create_post(user: user)
      create_post(topic: second_reply_post.topic)

      visit("/new?subset=topics")
      expect(topic_list).to have_topic(new_topic)

      topic_list_controls.dismiss_new

      expect(topic_list).to have_no_topics

      visit("/new?subset=replies")
      expect(topic_list).to have_topic(second_reply_post.topic)

      another_new_topic = Fabricate(:topic)

      visit("/new")
      expect(topic_list).to have_topic(another_new_topic)
      expect(topic_list).to have_topic(second_reply_post.topic)

      topic_list_controls.dismiss_new_and_stop_tracking

      expect(topic_list).to have_no_topics
    end

    context "with a tagged topic" do
      fab!(:tag)
      fab!(:tag_2, :tag)
      fab!(:tagged_topic) { Fabricate(:topic, tags: [tag]) }
      fab!(:tagged_first_post) { Fabricate(:post, topic: tagged_topic) }
      fab!(:tagged_topic_2) { Fabricate(:topic, tags: [tag_2]) }
      fab!(:tagged_second_post) { Fabricate(:post, topic: tagged_topic_2) }

      it "works on tag routes and on regular routes after visiting a tagged route" do
        sign_in(user)

        visit("/tag/#{tag.slug}/#{tag.id}/l/new")

        expect(topic_list).to have_topics(count: 1)
        expect(topic_list).to have_topic(tagged_first_post.topic)

        topic_list_controls.dismiss_new

        expect(topic_list).to have_no_topics

        visit("/new")
        expect(topic_list).to have_topic(post1.topic)

        visit("/tag/#{tag_2.slug}/#{tag_2.id}/l/new")

        expect(topic_list).to have_topics(count: 1)

        discovery.tag_drop.select_row_by_value("all-tags")

        expect(topic_list).to have_topics(count: 4)

        discovery.nav_item("new").click
        expect(topic_list).to have_topics(count: 3)

        topic_list_controls.dismiss_new

        expect(topic_list).to have_no_topics
      end
    end
  end
end
