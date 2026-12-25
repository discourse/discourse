# frozen_string_literal: true

RSpec.describe "Documentation legacy /knowledge-explorer compatibility redirects" do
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

  context "when clicking a link to /knowledge-explorer" do
    it "opens the configured homepage when legacy mode is enabled" do
      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/knowledge-explorer']").click

      expect(page).to have_current_path("/c/#{category.slug}/#{category.id}")
    end

    it "404s if docs legacy mode is disabled" do
      SiteSetting.documentation_docs_legacy_enabled = false

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/knowledge-explorer']").click

      expect(page).to have_css("div.page-not-found")
    end
  end
end
