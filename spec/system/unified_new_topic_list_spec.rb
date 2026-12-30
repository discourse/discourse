# frozen_string_literal: true

describe "Unified new topic list" do
  fab!(:user)
  fab!(:group) { Fabricate(:group, users: [user]) }
  fab!(:category)
  fab!(:tag)

  fab!(:new_reply) { Fabricate(:new_reply_topic, current_user: user) }
  fab!(:new_topic) { Fabricate(:post).topic }
  fab!(:old_topic) { Fabricate(:read_topic, current_user: user) }

  fab!(:new_reply_in_category) do
    Fabricate(:new_reply_topic, category: category, current_user: user)
  end

  fab!(:new_topic_in_category) do
    Fabricate(:post, topic: Fabricate(:topic, category: category)).topic
  end

  fab!(:old_topic_in_category) { Fabricate(:read_topic, category: category, current_user: user) }
  fab!(:new_reply_with_tag) { Fabricate(:new_reply_topic, tags: [tag], current_user: user) }

  fab!(:new_topic_with_tag) { Fabricate(:post, topic: Fabricate(:topic, tags: [tag])).topic }
  fab!(:old_topic_with_tag) { Fabricate(:read_topic, tags: [tag], current_user: user) }

  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:tabs_toggle) { PageObjects::Components::NewTopicListToggle.new }
  let(:empty_state) { PageObjects::Components::EmptyState.new }

  before { sign_in(user) }

  shared_examples "new list new topics and replies toggle" do
    it "switches tabs, respects subset query params, updates counts live, and hides when disabled" do
      SiteSetting.enable_unified_new = false
      visit("/new")
      expect(tabs_toggle).to be_not_rendered

      SiteSetting.enable_unified_new = true
      visit("/new?subset=topics")
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_active

      visit("/new?subset=replies")
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_active
      expect(tabs_toggle.topics_tab).to be_inactive

      visit("/new")
      expect(topic_list).to have_topics(count: 6)
      [
        new_reply,
        new_topic,
        new_reply_in_category,
        new_topic_in_category,
        new_reply_with_tag,
        new_topic_with_tag,
      ].each { |topic| expect(topic_list).to have_topic(topic) }

      expect(tabs_toggle.replies_tab).to have_count(3)
      expect(tabs_toggle.topics_tab).to have_count(3)
      expect(tabs_toggle.all_tab).to be_active
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_inactive

      tabs_toggle.topics_tab.click
      expect(topic_list).to have_topics(count: 3)
      [new_topic, new_topic_in_category, new_topic_with_tag].each do |topic|
        expect(topic_list).to have_topic(topic)
      end
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_active
      expect(tabs_toggle.replies_tab).to have_count(3)
      expect(tabs_toggle.topics_tab).to have_count(3)
      expect(page).to have_current_path("/new?subset=topics")

      tabs_toggle.all_tab.click
      expect(tabs_toggle.all_tab).to be_active
      expect(topic_list).to have_topics(count: 6)
      expect(page).to have_current_path("/new")

      tabs_toggle.replies_tab.click
      expect(topic_list).to have_topics(count: 3)
      [new_reply, new_reply_in_category, new_reply_with_tag].each do |topic|
        expect(topic_list).to have_topic(topic)
      end
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_active
      expect(tabs_toggle.topics_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to have_count(3)
      expect(tabs_toggle.topics_tab).to have_count(3)
      expect(page).to have_current_path("/new?subset=replies")

      tabs_toggle.all_tab.click
      expect(tabs_toggle.all_tab).to be_active
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(topic_list).to have_topics(count: 6)
      expect(page).to have_current_path("/new")
      expect(tabs_toggle.replies_tab).to have_count(3)
      expect(tabs_toggle.topics_tab).to have_count(3)

      TopicUser.update_last_read(user, new_reply_in_category.id, 2, 1, 1)
      expect(tabs_toggle.replies_tab).to have_count(2)
      expect(tabs_toggle.topics_tab).to have_count(3)

      TopicUser.update_last_read(user, new_topic.id, 1, 1, 1)
      expect(tabs_toggle.replies_tab).to have_count(2)
      expect(tabs_toggle.topics_tab).to have_count(2)
    end

    it "switches tabs, respects subset query params, and live-updates counts when scoped to a category or tag" do
      SiteSetting.enable_unified_new = true

      visit("/c/#{category.slug}/#{category.id}/l/new?subset=topics")
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_active

      visit("/c/#{category.slug}/#{category.id}/l/new?subset=replies")
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_active
      expect(tabs_toggle.topics_tab).to be_inactive

      visit("/c/#{category.slug}/#{category.id}/l/new")
      expect(topic_list).to have_topics(count: 2)
      expect(topic_list).to have_topic(new_reply_in_category)
      expect(topic_list).to have_topic(new_topic_in_category)
      expect(tabs_toggle.all_tab).to be_active
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(1)

      tabs_toggle.topics_tab.click
      expect(topic_list).to have_topics(count: 1)
      expect(topic_list).to have_topic(new_topic_in_category)
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_active
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(1)
      expect(page).to have_current_path("/c/#{category.slug}/#{category.id}/l/new?subset=topics")

      tabs_toggle.all_tab.click
      expect(tabs_toggle.all_tab).to be_active
      expect(topic_list).to have_topics(count: 2)

      tabs_toggle.replies_tab.click
      expect(topic_list).to have_topics(count: 1)
      expect(topic_list).to have_topic(new_reply_in_category)
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_active
      expect(tabs_toggle.topics_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(1)
      expect(page).to have_current_path("/c/#{category.slug}/#{category.id}/l/new?subset=replies")

      Fabricate(:post, topic: Fabricate(:topic, category: category))
      visit("/c/#{category.slug}/#{category.id}/l/new")
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(2)
      TopicUser.update_last_read(user, new_topic_in_category.id, 1, 1, 1)
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(1)

      visit("/tag/#{tag.slug}/#{tag.id}/l/new?subset=topics")
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_active

      visit("/tag/#{tag.slug}/#{tag.id}/l/new?subset=replies")
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_active
      expect(tabs_toggle.topics_tab).to be_inactive

      visit("/tag/#{tag.slug}/#{tag.id}/l/new")
      expect(topic_list).to have_topics(count: 2)
      expect(topic_list).to have_topic(new_reply_with_tag)
      expect(topic_list).to have_topic(new_topic_with_tag)
      expect(tabs_toggle.all_tab).to be_active
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(1)

      tabs_toggle.topics_tab.click
      expect(topic_list).to have_topics(count: 1)
      expect(topic_list).to have_topic(new_topic_with_tag)
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_inactive
      expect(tabs_toggle.topics_tab).to be_active
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(1)
      expect(page).to have_current_path("/tag/#{tag.slug}/#{tag.id}/l/new?subset=topics")

      tabs_toggle.all_tab.click
      expect(tabs_toggle.all_tab).to be_active
      expect(topic_list).to have_topics(count: 2)

      tabs_toggle.replies_tab.click
      expect(topic_list).to have_topics(count: 1)
      expect(topic_list).to have_topic(new_reply_with_tag)
      expect(tabs_toggle.all_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to be_active
      expect(tabs_toggle.topics_tab).to be_inactive
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(1)
      expect(page).to have_current_path("/tag/#{tag.slug}/#{tag.id}/l/new?subset=replies")

      Fabricate(:post, topic: Fabricate(:topic, tags: [tag]))
      visit("/tag/#{tag.slug}/#{tag.id}/l/new")
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(2)
      TopicUser.update_last_read(user, new_topic_with_tag.id, 1, 1, 1)
      expect(tabs_toggle.replies_tab).to have_count(1)
      expect(tabs_toggle.topics_tab).to have_count(1)
    end

    it "shows empty state CTAs when there are no new topics or no new replies" do
      SiteSetting.enable_unified_new = true

      [new_topic, new_topic_in_category, new_topic_with_tag].each do |topic|
        TopicUser.update_last_read(user, topic.id, 1, 1, 1)
      end

      visit("/new?subset=topics")
      expect(tabs_toggle).to be_rendered
      expect(tabs_toggle.all_tab).to be_visible
      expect(tabs_toggle.replies_tab).to be_visible
      expect(tabs_toggle.topics_tab).to be_visible
      expect(tabs_toggle.topics_tab).to be_active
      expect(empty_state).to have_cta_text(I18n.t("js.topic.browse_new_replies"))
      empty_state.click_cta
      expect(tabs_toggle.replies_tab).to be_active
      expect(page).to have_current_path("/new?subset=replies")

      TopicUser.where(
        user: user,
        topic_id: [new_topic.id, new_topic_in_category.id, new_topic_with_tag.id],
      ).delete_all
      [new_reply, new_reply_in_category, new_reply_with_tag].each do |topic|
        TopicUser.update_last_read(user, topic.id, 2, 1, 1)
      end

      visit("/new?subset=replies")
      expect(tabs_toggle).to be_rendered
      expect(tabs_toggle.all_tab).to be_visible
      expect(tabs_toggle.replies_tab).to be_visible
      expect(tabs_toggle.topics_tab).to be_visible
      expect(tabs_toggle.replies_tab).to be_active
      expect(empty_state).to have_cta_text(I18n.t("js.topic.browse_new_topics"))
      empty_state.click_cta
      expect(tabs_toggle.topics_tab).to be_active
      expect(page).to have_current_path("/new?subset=topics")
    end
  end

  context "when on mobile", mobile: true do
    include_examples "new list new topics and replies toggle"
  end

  context "when on desktop" do
    include_examples "new list new topics and replies toggle"
  end
end
