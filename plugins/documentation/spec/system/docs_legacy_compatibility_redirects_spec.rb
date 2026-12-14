# frozen_string_literal: true

RSpec.describe "Docs Category Sidebar" do
  fab!(:category, :category_with_definition)
  fab!(:topic) { Fabricate(:topic_with_op, category: category) }
  fab!(:source_topic) do
    Fabricate(:topic, category: category).tap { |t| Fabricate(:post, topic: t, raw: <<~MD) }
        - [Link to /docs?topic=ID](/docs?topic=#{topic.id})
        - [Link to a topic section](/docs?topic=#{topic.id}&lang=en#guides)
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
    it "opens the topic with the remaining query parameters and fragment" do
      SiteSetting.documentation_docs_legacy_enabled = true

      topic_page.visit_topic(source_topic)
      click_link "Link to a topic section"

      expect(topic_page).to have_topic_title(topic.title)
      expect(page).to have_current_path(
        /#{Regexp.escape(topic.relative_url)}\?lang=en#guides\z/,
        url: true,
      )
    end

    it "follows a deleted topic's permalink to its replacement" do
      SiteSetting.documentation_docs_legacy_enabled = true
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
    it "redirects to the topic if docs legacy mode is enabled" do
      SiteSetting.documentation_docs_legacy_enabled = true

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs']").click

      expect(page).to have_current_path("/c/#{category.slug}/#{category.id}")
    end

    it "asks before leaving an unsaved post translation" do
      SiteSetting.documentation_docs_legacy_enabled = true
      SiteSetting.documentation_homepage = "/about"
      SiteSetting.content_localization_supported_locales = "en|fr"
      SiteSetting.content_localization_enabled = true
      SiteSetting.post_menu += "|addTranslation"
      SiteSetting.post_menu_hidden_items += "|addTranslation"
      sign_in(Fabricate(:admin))
      composer = PageObjects::Components::Composer.new
      dialog = PageObjects::Components::Dialog.new

      topic_page.visit_topic(source_topic)
      topic_page.click_post_action_button(1, :show_more)
      topic_page.click_post_action_button(1, :add_translation)
      find(".post-action-menu__add-translation").click
      composer.fill_content("Bonjour le monde")
      topic_page.within_post(1) { click_link "Link to /docs", exact: true }

      dialog.click_no
      expect(composer).to have_value("Bonjour le monde")

      composer.clear_content
      fill_in "translated-topic-title", with: "Un titre traduit"
      topic_page.within_post(1) { click_link "Link to /docs", exact: true }
      dialog.click_danger
      expect(page).to have_current_path("/about")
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
