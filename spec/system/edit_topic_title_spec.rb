# frozen_string_literal: true

RSpec.describe "Edit topic title" do
  include ThemeScreenshotMarker

  fab!(:admin)
  fab!(:category) { Fabricate(:category, name: "Community product feedback") }
  fab!(:tags) do
    %w[accessibility design-feedback announcements].map { |name| Fabricate(:tag, name: name) }
  end
  fab!(:topic) do
    Fabricate(
      :topic,
      user: admin,
      category: category,
      tags: tags,
      title:
        "Making our community easier to use: share your ideas for navigation and accessibility",
    )
  end
  fab!(:post) { Fabricate(:post, topic: topic, user: admin) }
  fab!(:additional_tag) { Fabricate(:tag, name: "community-support") }

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:title_editor) { PageObjects::Components::TopicTitleEditor.new }
  let(:category_chooser) { PageObjects::Components::SelectKit.new(".category-chooser") }
  let(:tag_chooser) { PageObjects::Components::SelectKit.new(".mini-tag-chooser") }

  before do
    SiteSetting.tagging_enabled = true
    sign_in(admin)
  end

  it "lets the user edit a wrapping title and cancel a subsequent change" do
    topic_page.visit_topic(topic)
    expect(topic_page).to have_topic_title(topic.title)
    screenshot_marker(label: "title-editor-reading")
    metadata_first = title_editor.metadata_before_title?

    topic_page.click_topic_edit_title
    expect(topic_page).to have_topic_title_editor
    screenshot_marker(label: "title-editor-long")
    expect(title_editor.metadata_before_title?).to eq(metadata_first)

    category_chooser.expand
    expect(category_chooser).to be_expanded
    screenshot_marker(label: "title-editor-category")
    category_chooser.collapse

    title_editor.search_tags(additional_tag.name)
    expect(tag_chooser).to have_option_name(additional_tag.name)
    screenshot_marker(label: "title-editor-tags")
    tag_chooser.collapse_with_escape

    if RSpec.current_example.metadata[:mobile]
      page.driver.with_browser_page { |browser| browser.set_viewport_size(width: 320, height: 664) }
      screenshot_marker(label: "title-editor-narrow", only: :mobile)
      expect(title_editor).to have_controls_within_viewport
      page.driver.with_browser_page { |browser| browser.set_viewport_size(width: 390, height: 664) }
    end

    title_editor.fill_in_title("Improving our community")
    screenshot_marker(label: "title-editor-short")
    topic_page.click_topic_title_submit_edit
    page.refresh
    expect(topic_page).to have_topic_title("Improving our community")

    topic_page.click_topic_edit_title
    title_editor.fill_in_title("An unsaved change")
    topic_page.click_topic_title_cancel_edit
    expect(topic_page).to have_topic_title("Improving our community")
  end

  it "lets the user edit a private message title without obscuring its first line" do
    SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:admins]
    message = Fabricate(:private_message_topic, user: admin, title: topic.title, tags: tags)
    Fabricate(:post, topic: message, user: admin)

    topic_page.visit_topic(message)
    topic_page.click_topic_edit_title
    expect(topic_page).to have_topic_title_editor
    screenshot_marker(label: "title-editor-private-message")
    topic_page.click_topic_title_cancel_edit
    expect(topic_page).to have_topic_title(message.title)
  end

  it "keeps the edit buttons on screen with a long featured link", mobile: true do
    SiteSetting.topic_featured_link_enabled = true
    topic.update!(
      featured_link: "https://a-long-hyphenated-domain-for-community-feedback-and-support.com",
    )
    topic_page.visit_topic(topic)
    topic_page.click_topic_edit_title
    page.driver.with_browser_page { |browser| browser.set_viewport_size(width: 320, height: 664) }
    expect(title_editor).to have_featured_link
    screenshot_marker(label: "title-editor-featured-link", only: :mobile)
    expect(title_editor).to have_controls_within_viewport
  end

  it "keeps the envelope at the start of a mixed-direction private message title" do
    SiteSetting.support_mixed_text_direction = true
    message =
      Fabricate(
        :private_message_topic,
        user: admin,
        title: "كيف يمكننا تحسين تجربة استخدام المنتدى لجميع أفراد المجتمع؟",
      )
    Fabricate(:post, topic: message, user: admin)
    topic_page.visit_topic(message)
    topic_page.click_topic_edit_title
    expect(title_editor).to have_title_direction("rtl")
    screenshot_marker(label: "title-editor-mixed-direction")
    page.driver.with_browser_page { |browser| browser.set_viewport_size(width: 390, height: 664) }
    expect(title_editor).to have_controls_within_viewport
    title_editor.fill_in_title("A new subject")
    expect(title_editor).to have_title_direction("ltr")
    expect(title_editor).to have_controls_within_viewport
  end

  context "with the old select controls" do
    with_select_controls(false)

    it "shows a border around the category and tags" do
      topic_page.visit_topic(topic)
      topic_page.click_topic_edit_title
      expect(title_editor).to have_visible_border(find(".category-chooser .select-kit-header"))
      expect(title_editor).to have_visible_border(find(".mini-tag-chooser .select-kit-header"))
    end
  end

  context "with the new select controls" do
    with_select_controls(true)

    let(:category_select) do
      PageObjects::Components::UiKit::DSelect.at(".edit-category__wrapper .d-select-category")
    end
    let(:tag_select) do
      PageObjects::Components::UiKit::DSelect.at(".edit-tags__wrapper .d-select-tag")
    end

    it "shows a border around the category and tags" do
      topic_page.visit_topic(topic)
      topic_page.click_topic_edit_title
      expect(title_editor).to have_visible_border(category_select.root)
      expect(title_editor).to have_visible_border(tag_select.root)
    end
  end

  it "keeps the focused title visible in high contrast mode" do
    topic_page.visit_topic(topic)
    page.driver.with_browser_page do |browser|
      session = browser.context.new_cdp_session(browser)
      session.send_message(
        "Emulation.setEmulatedMedia",
        params: {
          features: [{ name: "forced-colors", value: "active" }],
        },
      )
      topic_page.click_topic_edit_title
      screenshot_marker(label: "title-editor-focus", only: :desktop)
      expect(title_editor).to have_visible_focus
    ensure
      begin
        session&.send_message("Emulation.setEmulatedMedia", params: { features: [] })
      ensure
        session&.detach
      end
    end
  end
end
