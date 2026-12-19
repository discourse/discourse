# frozen_string_literal: true

RSpec.describe "Nested replies flat view preference" do
  fab!(:user)
  fab!(:topic)
  fab!(:op) { Fabricate(:post, topic: topic, post_number: 1) }
  fab!(:replies) { Fabricate.times(12, :post, topic: topic) }
  fab!(:other_topic, :topic)
  fab!(:other_op) { Fabricate(:post, topic: other_topic, post_number: 1) }

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:nested_view) { PageObjects::Pages::NestedView.new }
  let(:cdp) { PageObjects::CDP.new }

  before do
    SiteSetting.nested_replies_enabled = true
    Fabricate(:nested_topic, topic: topic)
    Fabricate(:nested_topic, topic: other_topic)
  end

  def flat_view_set_up?
    page.evaluate_script(<<~JS)
      (() => {
        const topicController = Discourse.lookup("controller:topic");
        return (
          Discourse.lookup("controller:nested").topic === null &&
          Discourse.lookup("service:screen-track")._topicController === topicController
        );
      })()
    JS
  end

  it "remembers the flat view across nested topics until switched back" do
    SiteSetting.show_topic_map_in_topics_without_replies = false
    sign_in(user)
    nested_view.visit_nested(topic)
    expect(nested_view).to have_nested_view

    expect(page).to have_no_css(".nested-minimap-rail .nested-view-toggle")
    find(".nested-view__topic-map .nested-view-toggle.--to-flat").click

    expect(nested_view).to have_no_nested_view
    expect(topic_page).to have_post_number(2)
    expect(flat_view_set_up?).to eq(true)
    expect(user.user_option.reload.prefer_flat_replies).to eq(true)

    topic_page.visit_topic(other_topic)
    expect(nested_view).to have_no_nested_view
    expect(page).to have_no_css(".nested-view-toggle")

    find(".topic-footer-main-buttons .toggle-nested-view").click

    expect(nested_view).to have_nested_view
    expect(user.user_option.reload.prefer_flat_replies).to eq(false)
    expect(page).to have_css(".nested-view-toggle.--to-flat", count: 1)
  end

  it "switches from the mobile thread map and back from the topic map", mobile: true do
    sign_in(user)
    nested_view.visit_nested(topic)
    expect(page).to have_css(".nested-view__topic-map .nested-view-toggle.--to-flat")
    find(".nested-view__minimap-trigger").click
    find(".nested-minimap-drawer .nested-view-toggle.--to-flat").click

    expect(topic_page).to have_post_number(2)
    find(".post__topic-map .nested-view-toggle.--to-nested").click
    expect(page).to have_css(".nested-view__minimap-trigger")
  end

  it "keeps the post being read when switching views" do
    sign_in(user)
    nested_view.visit_nested(topic)
    expect(nested_view).to have_nested_view
    nested_view.scroll_post_near_top(replies.find { |post| post.post_number == 3 })

    find(".nested-minimap-rail .nested-view-toggle.--to-flat").click

    expect(nested_view).to have_no_nested_view
    expect(page).to have_current_path("/t/#{topic.slug}/#{topic.id}/3", ignore_query: true)
    expect(topic_page).to have_post_number(3)
    expect(flat_view_set_up?).to eq(true)
    try_until_success do
      visible = topic_page.post_by_number(3).evaluate_script(<<~JS)
        (() => {
          const rect = this.getBoundingClientRect();
          const header = parseInt(
            document.documentElement.style.getPropertyValue("--header-offset"), 10
          ) || 0;
          return rect.bottom > header && rect.top < window.innerHeight;
        })()
      JS
      expect(visible).to eq(true)
    end
  end

  it "returns to the opening post after switching back from the top of the flat stream" do
    sign_in(user)
    nested_view.visit_nested(topic)
    expect(nested_view).to have_nested_view
    nested_view.scroll_to_position(650)
    find(".nested-minimap-rail .nested-view-toggle.--to-flat").click
    expect(topic_page).to have_post_number(2)

    nested_view.scroll_to_position(0)
    find(".post__topic-map .nested-view-toggle.--to-nested").click
    expect(nested_view).to have_nested_view
    expect(nested_view.scroll_position_after_restore_window).to be < 100
  end

  it "keeps the linked post when switching from a single thread" do
    sign_in(user)
    nested_view.visit_nested_context(topic, post_number: 3)
    expect(nested_view).to have_context_view

    find(".nested-view__topic-map .nested-view-toggle.--to-flat").click

    expect(nested_view).to have_no_nested_view
    expect(page).to have_current_path("/t/#{topic.slug}/#{topic.id}/3", ignore_query: true)
    expect(topic_page).to have_post_number(3)
    expect(flat_view_set_up?).to eq(true)
  end

  it "doesn't cancel a navigation started while the preference was saving" do
    sign_in(user)
    nested_view.visit_nested(topic)
    expect(nested_view).to have_nested_view
    nested_view.scroll_post_near_top(replies.find { |post| post.post_number == 3 })
    expect(page).to have_css(".nested-minimap-rail .nested-view-toggle")

    cdp.with_paused_request(%r{/u/#{user.username_lower}\.json}) do |save|
      cdp.with_paused_request(%r{/latest\.json}) do |latest|
        # A normal click waits for the held requests.
        page.execute_script(
          "document.querySelector('.nested-minimap-rail .nested-view-toggle').click()",
        )
        save.wait
        page.execute_script("document.querySelector('#site-logo').click()")
        latest.wait

        save.resume
        expect(page).to have_css(".nested-view-toggle.--to-nested")
      end
    end

    expect(page).to have_css(".topic-list")
    expect(page).to have_current_path("/")
  end

  it "carries an anonymous flat view over to the account on login" do
    nested_view.visit_nested(topic)
    find(".nested-view__topic-map .nested-view-toggle.--to-flat").click
    expect(nested_view).to have_no_nested_view

    sign_in(user)
    topic_page.visit_topic(other_topic)

    expect(nested_view).to have_no_nested_view
    try_until_success { expect(user.user_option.reload.prefer_flat_replies).to eq(true) }
  end

  it "remembers an anonymous user's flat view in the browser" do
    SiteSetting.show_topic_map_in_topics_without_replies = false
    nested_view.visit_nested(topic)
    expect(nested_view).to have_nested_view

    find(".nested-view__topic-map .nested-view-toggle.--to-flat").click

    expect(nested_view).to have_no_nested_view
    expect(topic_page).to have_post_number(2)

    topic_page.visit_topic(other_topic)
    page.refresh
    expect(nested_view).to have_no_nested_view

    find("#topic-footer-buttons .toggle-nested-view").click

    expect(nested_view).to have_nested_view
  end

  it "shows nested topics as threads with no switch when the site doesn't allow the flat view" do
    SiteSetting.nested_replies_allow_flat_view = false
    user.user_option.update!(prefer_flat_replies: true)
    sign_in(user)

    topic_page.visit_topic(topic)

    expect(nested_view).to have_nested_view
    expect(page).to have_no_css(".nested-view-toggle")
    expect(page).to have_no_css(".toggle-nested-view")

    visit("/u/#{user.username}/preferences/interface")
    expect(page).to have_css(".pref-external-links")
    expect(page).to have_no_css(".pref-prefer-flat-replies")
  end
end
