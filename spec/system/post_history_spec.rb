# frozen_string_literal: true

describe "Post history raw comparison" do
  include ThemeScreenshotMarker

  fab!(:user, :trust_level_1)
  fab!(:topic) { Fabricate(:topic, user:, title: "Planning our next community meetup") }
  fab!(:post) do
    Fabricate(
      :post,
      topic:,
      user:,
      raw:
        "Let's meet on **Saturday** at 10am.\n\n- Bring coffee\n- Bring board games\n\nDetails: https://example.com/community/meetups/next-weekend/planning-and-preparation",
    )
  end

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:post_history_modal) { PageObjects::Modals::PostHistory.new }

  before do
    SiteSetting.editing_grace_period = 0
    post.revise(
      user,
      raw:
        "Let's meet on **Sunday** at 11am.\n\n- Bring coffee and snacks\n- Bring board games\n\nDetails: https://example.com/community/meetups/next-weekend/updated-planning-and-preparation",
    )

    topic_page.visit_topic(topic)
    topic_page.open_post_history(post)
  end

  it "lets users switch to raw and back while keeping the desktop layout" do
    expect(post_history_modal).to have_split_rendered_diff
    post_history_modal.display_raw
    expect(post_history_modal).to have_raw_diff
    screenshot_marker(label: "post-history-raw-split", only: :desktop)

    post_history_modal.display_unified
    expect(post_history_modal).to have_unified_raw_diff
    screenshot_marker(label: "post-history-raw-unified", only: :desktop)

    post_history_modal.display_rendered
    expect(post_history_modal).to have_inline_diff
  end

  it "starts unified and lets users change raw layouts from the mobile menu", mobile: true do
    expect(post_history_modal).to have_inline_diff
    post_history_modal.display_raw
    expect(post_history_modal).to have_unified_raw_diff
    screenshot_marker(label: "post-history-raw-unified", only: :mobile)

    resize_window(width: 320) do
      expect(post_history_modal).to have_content_within_viewport
      screenshot_marker(label: "post-history-raw-narrow", only: :mobile)

      post_history_modal.open_layout_menu.display_split
      expect(post_history_modal).to have_raw_diff
      expect(post_history_modal).to have_content_within_viewport

      post_history_modal.open_layout_menu.display_unified
      expect(post_history_modal).to have_unified_raw_diff
    end
  end
end

describe "Post history with tag changes" do
  fab!(:admin)
  fab!(:tag1) { Fabricate(:tag, name: "alpha") }
  fab!(:tag2) { Fabricate(:tag, name: "beta") }
  fab!(:tag3) { Fabricate(:tag, name: "gamma") }
  fab!(:tag4) { Fabricate(:tag, name: "delta") }
  fab!(:topic) { Fabricate(:topic, user: admin, tags: [tag2, tag3]) }
  fab!(:post) { Fabricate(:post, topic:, user: admin, version: 2) }

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:post_history_modal) { PageObjects::Modals::PostHistory.new }
  let(:mini_tag_chooser) { PageObjects::Components::SelectKit.new(".mini-tag-chooser") }

  before do
    SiteSetting.tagging_enabled = true
    SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
    SiteSetting.editing_grace_period = 0

    # a 'legacy' revision with string-array format for tags
    Fabricate(
      :post_revision,
      post: post,
      user: admin,
      number: 2,
      modifications: {
        "tags" => [[tag1.name], [tag2.name, tag3.name]],
      },
    )
  end

  it "shows tag changes from legacy format and new edits" do
    sign_in(admin)
    topic_page.visit_topic(topic)

    expect(page).to have_css(".post-info.edits")
    find(".post-info.edits").click
    expect(post_history_modal).to have_tag_changes
    expect(post_history_modal.deleted_tags).to contain_exactly(tag1.name)
    expect(post_history_modal.inserted_tags).to contain_exactly(tag2.name, tag3.name)

    post_history_modal.close

    # make a new edit: remove beta, add delta
    topic_page.click_topic_edit_title
    mini_tag_chooser.expand
    mini_tag_chooser.select_row_by_name(tag4.name)
    mini_tag_chooser.unselect_by_name(tag2.name)
    topic_page.click_topic_title_submit_edit

    expect(topic_page.topic_tags).to contain_exactly(tag3.name, tag4.name)
    expect(page).to have_css(".post-info.edits")
    find(".post-info.edits").click

    # verify new revision shows correctly (beta, gamma -> gamma, delta)
    expect(post_history_modal).to have_tag_changes
    expect(post_history_modal.deleted_tags).to contain_exactly(tag2.name)
    expect(post_history_modal.inserted_tags).to contain_exactly(tag4.name)

    # verify legacy format
    post_history_modal.click_previous_revision
    expect(post_history_modal).to have_deleted_tag(tag1.name)
    expect(post_history_modal.deleted_tags).to contain_exactly(tag1.name)
    expect(post_history_modal.inserted_tags).to contain_exactly(tag2.name, tag3.name)
  end
end

describe "Post history with a hidden revision" do
  include ThemeScreenshotMarker

  fab!(:admin)
  fab!(:post_owner, :user)
  fab!(:topic) { Fabricate(:topic, user: post_owner) }
  fab!(:post) { Fabricate(:post, topic: topic, user: post_owner, raw: "Initial public version") }

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:post_history_modal) { PageObjects::Modals::PostHistory.new }

  before do
    SiteSetting.editing_grace_period = 0

    post.revise(post_owner, raw: "Second public version")
    post.revise(post_owner, raw: "Hidden secret version")
    post.revise(post_owner, raw: "Latest public version")
    post.revisions.find_by(number: 3).hide!
  end

  it "tells anonymous users why a diff can't be displayed instead of showing a blank space" do
    topic_page.visit_topic(topic)
    find(".post-info.edits").click

    expect(post_history_modal).to have_hidden_diff_notice
    screenshot_marker(label: "post-history-hidden-edit", only: :desktop)

    post_history_modal.click_previous_revision

    expect(post_history_modal).to have_hidden_diff_notice
  end

  it "still shows the diffs around the hidden revision to staff" do
    sign_in(admin)
    topic_page.visit_topic(topic)
    find(".post-info.edits").click

    expect(post_history_modal).to have_no_hidden_diff_notice
    expect(post_history_modal).to have_body_diff("Latest public version")
  end
end

describe "Post history with an unlisted revision" do
  fab!(:admin)
  fab!(:post_owner, :user)
  fab!(:topic) { Fabricate(:topic, user: post_owner) }
  fab!(:post) { Fabricate(:post, topic: topic, user: post_owner, raw: "Initial public version") }

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:post_history_modal) { PageObjects::Modals::PostHistory.new }

  before do
    SiteSetting.editing_grace_period = 0

    post.revise(post_owner, raw: "Second public version")
    post.revise(post_owner, raw: "Noisy intermediate version")
    post.revise(post_owner, raw: "Latest public version")
  end

  it "lets staff unlist a revision" do
    sign_in(admin)
    topic_page.visit_topic(topic)
    find(".post-info.edits").click
    post_history_modal.click_previous_revision

    expect(post_history_modal).to have_body_diff("Noisy intermediate version")
    expect(post_history_modal).to have_no_unlisted_marker

    post_history_modal.choose_visibility("unlisted")

    expect(post_history_modal).to have_unlisted_marker

    resize_window(width: 320) { expect(post_history_modal).to have_revision_arrows_inside_controls }
  end

  it "keeps all revision arrows inside the footer on a narrow screen", mobile: true do
    page.current_window.resize_to(320, 740)
    sign_in(admin)
    topic_page.visit_topic(topic)
    topic_page.open_post_history(post)

    expect(post_history_modal).to have_revision_arrows_inside_controls
  end

  it "skips the unlisted revision for users until they show all edits" do
    post.revisions.find_by(number: 3).unlist!

    topic_page.visit_topic(topic)
    find(".post-info.edits").click
    post_history_modal.click_previous_revision

    expect(post_history_modal).to have_body_diff("Second public version")
    expect(post_history_modal).to have_no_body_diff("Noisy intermediate version")

    post_history_modal.show_all_edits.click_next_revision

    expect(post_history_modal).to have_unlisted_marker
    expect(post_history_modal).to have_body_diff("Noisy intermediate version")
  end
end
