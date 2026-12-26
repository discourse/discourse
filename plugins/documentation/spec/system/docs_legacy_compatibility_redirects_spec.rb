# frozen_string_literal: true

RSpec.describe "Legacy Docs redirects" do
  fab!(:category, :category_with_definition)
  fab!(:topic) { Fabricate(:topic_with_op, category: category) }
  fab!(:source_topic) do
    Fabricate(:topic, category: category).tap { |t| Fabricate(:post, topic: t, raw: <<~MD) }
        - [Link to /docs?topic=ID](/docs?topic=#{topic.id})
        - [Link to a topic section](/docs?topic=#{topic.id}&lang=en#guides)
        - [Link to /docs](/docs)
        - [Docs in English](/docs?lang=en)
        - [Link to a section](/docs?lang=en#guides)
        - [Unrelated link](/docs-archive)
        - [Link to /knowledge-explorer](/knowledge-explorer)
      MD
  end

  let(:composer) { PageObjects::Components::Composer.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  before do
    GlobalSetting.stubs(:docs_path).returns("docs")

    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_docs_legacy_enabled = true
    SiteSetting.documentation_homepage = "/c/#{category.slug}/#{category.id}"
  end

  context "when clicking a link to /docs?topic=ID" do
    it "preserves the topic link's query and fragment in browsers without URL.parse" do
      SiteSetting.documentation_homepage = ""

      topic_page.visit_topic(source_topic)
      page.execute_script("delete URL.parse")
      click_link "Link to a topic section"

      expect(topic_page).to have_topic_title(topic.title)
      expect(page).to have_current_path(
        /#{Regexp.escape(topic.relative_url)}\?lang=en#guides\z/,
        url: true,
      )
    end

    it "follows a deleted topic's permalink to its replacement" do
      replacement = Fabricate(:topic_with_op, category:)
      topic.trash!(Discourse.system_user)
      Fabricate(:permalink, url: topic.relative_url, topic: replacement)

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs?topic=#{topic.id}']").click

      expect(topic_page).to have_topic_title(replacement.title)
    end

    it "404s if docs legacy mode is disabled" do
      SiteSetting.documentation_docs_legacy_enabled = false

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs?topic=#{topic.id}']").click

      expect(page).to have_css("div.page-not-found")
    end
  end

  context "when clicking a link to /docs" do
    let(:reply) { "A reply that cannot be saved as a draft" }

    def compose_reply_at_draft_limit
      SiteSetting.max_drafts_per_user = 1
      user = Fabricate(:user)
      Fabricate(:draft, user:)
      sign_in(user)
      topic_page.visit_topic_and_open_composer(source_topic)
      composer.fill_content(reply)
      expect(page).to have_css("#draft-status .draft-error")
    end

    it "opens the configured homepage when legacy mode is enabled" do
      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs']").click

      expect(page).to have_current_path("/c/#{category.slug}/#{category.id}")
    end

    it "keeps an unsaved reply open on the 404 page when no homepage is configured" do
      SiteSetting.documentation_homepage = ""
      compose_reply_at_draft_limit

      click_link "Link to /docs", exact: true

      expect(page).to have_current_path("/404")
      expect(page).to have_css("div.page-not-found")
      expect(composer).to have_value(reply)
      expect(dialog).to be_closed
    end

    it "keeps the reply open when a local homepage link has a query and autosave failed" do
      SiteSetting.documentation_homepage = "/about"
      compose_reply_at_draft_limit

      click_link "Docs in English"

      expect(page).to have_current_path("/about?lang=en")
      expect(composer).to have_value(reply)
    end

    it "asks before discarding an unsaved reply when the homepage URL is malformed" do
      SiteSetting.documentation_homepage = "https://[invalid"
      compose_reply_at_draft_limit

      click_link "Docs in English"
      dialog.click_no

      expect(topic_page).to have_topic_title(source_topic.title)
      expect(composer).to have_value(reply)
    end
  end
end
