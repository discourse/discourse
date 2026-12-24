# frozen_string_literal: true

describe "Documentation simple mode" do
  fab!(:admin)
  fab!(:category, :category_with_definition)
  fab!(:documentation_category)
  fab!(:documentation_topic) { Fabricate(:topic_with_op, category: documentation_category) }
  fab!(:documentation_topic_2) { Fabricate(:topic_with_op, category: documentation_category) }
  fab!(:reply_1) { Fabricate(:post, topic: documentation_topic, raw: "This is the first reply") }
  fab!(:reply_2) { Fabricate(:post, topic: documentation_topic, raw: "This is the second reply") }
  fab!(:reply_3) { Fabricate(:post, topic: documentation_topic, raw: "This is the third reply") }
  fab!(:reply_on_topic_2) do
    Fabricate(:post, topic: documentation_topic_2, raw: "A reply on the second doc topic")
  end
  fab!(:index_topic) do
    Fabricate(:topic, category: documentation_category).tap do |t|
      Fabricate(:post, topic: t, raw: <<~MD)
        ## Docs

        * [#{documentation_topic.title}](/t/#{documentation_topic.slug}/#{documentation_topic.id})
        * [#{documentation_topic_2.title}](/t/#{documentation_topic_2.slug}/#{documentation_topic_2.id})
      MD
    end
  end

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:toggle) { PageObjects::Components::DocSimpleModeToggle.new }
  let(:banner) { PageObjects::Components::AdminChangesBanner.new }
  let(:form) { PageObjects::Components::FormKit.new(".form-kit") }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    SiteSetting.documentation_simple_mode = true

    Documentation::Index
      .create!(category: documentation_category, index_topic: index_topic)
      .tap do |index|
        section = index.sidebar_sections.create!(title: "Docs", position: 0)
        section.sidebar_links.create!(
          title: documentation_topic.title,
          href: documentation_topic.relative_url,
          topic: documentation_topic,
          position: 0,
        )
        section.sidebar_links.create!(
          title: documentation_topic_2.title,
          href: documentation_topic_2.relative_url,
          topic: documentation_topic_2,
          position: 1,
        )
      end

    sign_in(admin)
  end

  it "hides replies and shows them on toggle" do
    topic_page.visit_topic(documentation_topic)

    expect(page).to have_css("[data-post-number='1']")
    expect(page).to have_css("[data-post-number='1'] .main-avatar img[width='24']")
    expect(page).to have_no_css("[data-post-number='2']")
    expect(page).to have_no_css("[data-post-number='3']")
    expect(page).to have_no_css("[data-post-number='4']")
    expect(page).to have_no_css(".post__topic-map.--op", visible: :visible)

    expect(toggle).to have_show_comments_button(count: 3)

    toggle.click_toggle

    expect(page).to have_css("[data-post-number='2']")
    expect(page).to have_css("[data-post-number='2'] .main-avatar img[width='24']")
    expect(page).to have_css("[data-post-number='3']")
    expect(page).to have_css("[data-post-number='4']")

    expect(toggle).to have_hide_comments_button

    toggle.click_toggle

    expect(page).to have_no_css("[data-post-number='2']")
    expect(page).to have_no_css("[data-post-number='3']")
    expect(page).to have_no_css("[data-post-number='4']")

    toggle.click_toggle

    expect(page).to have_css("[data-post-number='2']")
    expect(page).to have_css("[data-post-number='3']")
    expect(page).to have_css("[data-post-number='4']")

    expect(toggle).to have_hide_comments_button
  end

  it "auto-expands comments when entering on a reply url" do
    visit("#{documentation_topic.relative_url}/#{reply_3.post_number}")

    expect(toggle).to have_hide_comments_button
    expect(page).to have_css("[data-post-number='2']")
    expect(page).to have_css("[data-post-number='3']")
    expect(page).to have_css("[data-post-number='4']")
  end

  it "keeps avatar flair small when entering on a reply without the first post loaded" do
    replier = Fabricate(:user)
    flair_group = Fabricate(:group, flair_icon: "bars", flair_bg_color: "CC0000")
    flair_group.add(replier)
    replier.update!(flair_group:)
    Fabricate.times(TopicView.chunk_size, :post, topic: documentation_topic, user: replier)
    last_post_number = documentation_topic.reload.highest_post_number

    visit("#{documentation_topic.relative_url}/#{last_post_number}")

    expect(page).to have_css(
      "[data-post-number='#{last_post_number}'] .avatar-flair",
      style: {
        width: "12px",
      },
    )
    expect(page).to have_no_css("#post_1")
  end

  it "preserves expanded state across an in-session post stream refresh" do
    topic_page.visit_topic(documentation_topic)

    toggle.click_toggle
    expect(toggle).to have_hide_comments_button
    expect(page).to have_css("[data-post-number='2']")

    # Trigger an in-session refresh (e.g., the same code path filters and the
    # back/forward URL handler use). The postStream instance is preserved, so
    # the user's expanded choice should survive.
    page.execute_script(<<~JS)
      (function() {
        const container = window.Discourse.__container__;
        const topicController = container.lookup("controller:topic");
        topicController.model.postStream.refresh();
      })();
    JS

    expect(toggle).to have_hide_comments_button
    expect(page).to have_css("[data-post-number='2']")
    expect(page).to have_css("[data-post-number='3']")
    expect(page).to have_css("[data-post-number='4']")
  end

  it "expands and shows the user's own reply immediately after posting" do
    topic_page.visit_topic(documentation_topic)

    expect(toggle).to have_show_comments_button(count: 3)

    topic_page.click_reply_button
    topic_page.send_reply("This is my own new reply")

    expect(page).to have_css("[data-post-number='5']", text: "This is my own new reply")
    expect(toggle).to have_hide_comments_button
    expect(page).to have_css("[data-post-number='2']")
    expect(page).to have_css("[data-post-number='3']")
    expect(page).to have_css("[data-post-number='4']")
  end

  it "resets comments state when navigating between doc topics" do
    topic_page.visit_topic(documentation_topic)

    toggle.click_toggle
    expect(page).to have_css("[data-post-number='2']")

    find(
      ".sidebar-section-link[data-link-name*='#{documentation_topic_2.title.parameterize}']",
    ).click

    expect(page).to have_css("h1 .fancy-title", text: documentation_topic_2.title)
    expect(page).to have_no_css("[data-post-number='2']")
    expect(toggle).to have_show_comments_button(count: 1)
  end

  it "simplifies the topic list for documentation categories" do
    visit("/c/#{documentation_category.slug}/#{documentation_category.id}")

    expect(page).to have_css(".topic-list.doc-simple-mode")
    expect(page).to have_no_css(".topic-list .posters")
    expect(page).to have_no_css(".topic-list .replies")
    expect(page).to have_css(".topic-list th", text: I18n.t("js.documentation.simple_mode.updated"))
  end

  it "does not simplify the topic list for other categories" do
    visit("/c/#{category.slug}/#{category.id}")

    expect(page).to have_no_css(".topic-list.doc-simple-mode")
    expect(page).to have_css(".topic-list .posters")
  end

  it "does not affect other categories" do
    regular_topic = Fabricate(:topic_with_op, category: category)
    Fabricate(:post, topic: regular_topic, raw: "A reply in a regular topic")

    topic_page.visit_topic(regular_topic)

    expect(page).to have_css("[data-post-number='1']")
    expect(page).to have_css("[data-post-number='2']")
    expect(toggle).to have_no_toggle
  end

  it "lets admins disable simple mode for a Documentation category" do
    visit("/c/#{documentation_category.slug}/edit/settings")

    field = form.field("custom_fields.doc_simple_mode")
    expect(field).to have_value(true)

    field.toggle
    banner.click_save
    expect(banner).to be_hidden
    expect(field).to have_value(false)

    field.toggle
    banner.click_save
    expect(banner).to be_hidden
    expect(field).to have_value(true)

    field.toggle
    banner.click_save
    expect(banner).to be_hidden

    page.refresh
    expect(field).to have_value(false)

    topic_page.visit_topic(documentation_topic)
    expect(page).to have_css("[data-post-number='1'] .main-avatar img[width='48']")
    expect(page).to have_css("[data-post-number='2']")
    expect(toggle).to have_no_toggle

    visit("/c/#{documentation_category.slug}/#{documentation_category.id}")
    expect(page).to have_css(".topic-list .posters")
  end

  it "does not apply when setting is disabled" do
    SiteSetting.documentation_simple_mode = false

    topic_page.visit_topic(documentation_topic)

    expect(page).to have_css("[data-post-number='1']")
    expect(page).to have_css("[data-post-number='2']")
    expect(toggle).to have_no_toggle
  end
end
