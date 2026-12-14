# frozen_string_literal: true

RSpec.describe "Docs Category Sidebar" do
  fab!(:category, :category_with_definition)
  fab!(:topic) { Fabricate(:topic_with_op, category: category) }
  fab!(:source_topic) do
    Fabricate(:topic, category: category).tap { |t| Fabricate(:post, topic: t, raw: <<~MD) }
        - [Link to /docs?topic=ID](/docs?topic=#{topic.id})
        - [Link to /docs](/docs)
        - [Link to a section](/docs?lang=en#guides)
        - [Unrelated link](/docs-archive)
        - [Link to /knowledge-explorer](/knowledge-explorer)
      MD
  end

  let(:category_page) { PageObjects::Pages::Category.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }

  before do
    GlobalSetting.stubs(:docs_path).returns("docs")

    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_homepage = "/c/#{category.slug}/#{category.id}"
  end

  context "when clicking a link to /docs?topic=ID" do
    it "redirects to the topic if docs legacy mode is enabled" do
      SiteSetting.documentation_docs_legacy_enabled = true

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs?topic=#{topic.id}']").click

      expect(topic_page).to have_topic_title(topic.title)
    end

    it "404s if docs legacy mode is disabled" do
      SiteSetting.documentation_docs_legacy_enabled = false

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs?topic=#{topic.id}']").click

      expect(page).to have_css("div.page-not-found")
    end
  end

  context "when clicking a link to /docs" do
    it "redirects to the topic if docs legacy mode is enabled" do
      SiteSetting.documentation_docs_legacy_enabled = true

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs']").click

      expect(page).to have_current_path("/c/#{category.slug}/#{category.id}")
    end

    it "keeps a local homepage inside the forum subfolder" do
      set_subfolder "/forum"
      category.clear_url_cache
      SiteSetting.documentation_docs_legacy_enabled = true
      SiteSetting.documentation_homepage = "/about"
      source = Fabricate(:topic_with_op, category:, raw: "[Legacy Docs](/forum/docs)")

      topic_page.visit_topic(source)
      click_link "Legacy Docs"

      expect(page).to have_current_path("/forum/about")
    ensure
      category.clear_url_cache
    end

    it "keeps the query and fragment when redirecting to the homepage" do
      SiteSetting.documentation_docs_legacy_enabled = true

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs?lang=en#guides']").click

      expect(page).to have_current_path(
        %r{/c/#{category.slug}/#{category.id}\?lang=en#guides\z},
        url: true,
      )
    end

    it "leaves unrelated paths to the normal router" do
      SiteSetting.documentation_docs_legacy_enabled = true

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs-archive']").click

      expect(page).to have_css("div.page-not-found")
    end

    it "404s if docs legacy mode is disabled" do
      SiteSetting.documentation_docs_legacy_enabled = false

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs']").click

      expect(page).to have_css("div.page-not-found")
    end

    context "when clicking a link to /knowledge-explorer" do
      it "redirects to the topic if docs legacy mode is enabled" do
        SiteSetting.documentation_docs_legacy_enabled = true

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
end
