# frozen_string_literal: true

describe "glimmer topic list" do
  fab!(:user)

  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:category_list) { PageObjects::Components::CategoryList.new }

  before { sign_in(user) }

  it "renders discovery lists, suggested topics, unpinning, and visited styling" do
    SiteSetting.enable_unified_new = true
    SiteSetting.desktop_category_page_style = "categories_with_featured_topics"

    category = Fabricate(:category)
    pinned_topic =
      Fabricate(:topic, category: category, pinned_globally: true, pinned_at: Time.current)
    Fabricate(:post, topic: pinned_topic)
    new_reply = Fabricate(:new_reply_topic, current_user: user, count: 3)

    visit("/new")

    expect(topic_list).to have_topics(count: 2)
    expect(page).to have_css(".topics-replies-toggle.--all")
    expect(page).to have_css(".topics-replies-toggle.--topics")
    expect(page).to have_css(".topics-replies-toggle.--replies")

    not_visited_topic = Fabricate(:post).topic
    visited_topic = Fabricate(:post).topic
    newest_uncategorized_topic = Fabricate(:post).topic
    CategoryFeaturedTopic.feature_topics

    visit("/latest")

    expect(topic_list).to have_topics(count: 5)
    expect(page).to have_css(".topic-list-item .d-icon-thumbtack:not(.unpinned)")

    find(".topic-list-item .d-icon-thumbtack").click
    expect(page).to have_css(".topic-list-item .d-icon-thumbtack.unpinned")

    wait_for { TopicUser.exists?(topic: pinned_topic, user:) }
    expect(TopicUser.find_by(topic: pinned_topic, user:).cleared_pinned_at).to_not be_nil

    visit("/categories")

    expect(category_list).to have_topic(pinned_topic)
    expect(category_list).to have_topic(newest_uncategorized_topic)

    visit(visited_topic.relative_url)
    expect(page).to have_css("#post_1")

    expect(topic_page).to have_suggested_topic(not_visited_topic)
    expect(page).to have_css(
      "[data-topic-id='#{not_visited_topic.id}'] a.badge-notification.new-topic",
    )

    expect(topic_page).to have_suggested_topic(new_reply)
    expect(find("[data-topic-id='#{new_reply.id}'] a.badge-notification.unread-posts").text).to eq(
      "3",
    )

    # Visit registration in screen tracking is async. Wait for it before navigating away.
    visited_check_js = <<~JS
      (() => {
        const tracking = Discourse.lookup("service:topic-tracking-state");
        const state = tracking.findState(#{visited_topic.id});
        return state && state.last_read_post_number >= state.highest_post_number;
      })()
    JS
    wait_for(timeout: 5) { page.evaluate_script(visited_check_js) }

    # Clicking the logo is "safer" than visiting /latest so the client-side
    # app can update the visited status of the topic
    find("#site-logo").click

    visited_color =
      find(
        ".topic-list .topic-list-item[data-topic-id='#{visited_topic.id}'].visited a.title",
      ).style("color")
    not_visited_color =
      find(
        ".topic-list .topic-list-item[data-topic-id='#{not_visited_topic.id}']:not(.visited) a.title",
      ).style("color")

    expect(visited_color).to_not eq(not_visited_color)
  end

  describe "topic highlighting" do
    it "highlights newly received topics and the previous topic after navigation" do
      topic = Fabricate(:read_topic, current_user: user)

      visit("/latest")
      expect(topic_list).to have_topic(topic)

      new_topic = Fabricate(:post).topic
      TopicTrackingState.publish_new(new_topic)

      topic_list.had_new_topics_alert?
      topic_list.click_new_topics_alert

      expect(topic_list).to have_highlighted_topic(new_topic)
      expect(topic_list).to have_no_highlighted_topic(topic)
      topic_list.visit_topic(topic)

      expect(topic_page).to have_topic_title(topic.title)

      page.go_back

      expect(topic_list).to have_highlighted_topic(topic)
    end
  end

  describe "bulk topic selection" do
    fab!(:user, :moderator)

    it "shows the buttons and checkboxes" do
      topics = Fabricate.times(2, :topic)
      visit("/latest")

      find("button.bulk-select").click
      expect(topic_list).to have_topic_checkbox(topics.first)
      expect(page).to have_no_css("button.bulk-select-topics-dropdown-trigger")

      topic_list.click_topic_checkbox(topics.first)
      expect(page).to have_css("button.bulk-select-topics-dropdown-trigger")
    end

    context "when on mobile", mobile: true do
      it "shows the buttons and checkboxes" do
        topics = Fabricate.times(2, :topic)
        visit("/latest")

        find("button.bulk-select").click
        expect(topic_list).to have_topic_checkbox(topics.first)
        expect(page).to have_no_css("button.bulk-select-topics-dropdown-trigger")

        topic_list.click_topic_checkbox(topics.first)
        expect(page).to have_css("button.bulk-select-topics-dropdown-trigger")
      end
    end
  end
end
