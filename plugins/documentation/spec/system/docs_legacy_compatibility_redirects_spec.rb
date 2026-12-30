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

    it "asks before following a homepage permalink to another site" do
      Fabricate(:permalink, url: "old-handbook", external_url: "https://example.com/handbook")
      SiteSetting.documentation_homepage = "/old-handbook"
      compose_reply_at_draft_limit

      click_link "Link to /docs", exact: true
      dialog.click_no

      expect(topic_page).to have_topic_title(source_topic.title)
      expect(composer).to have_value(reply)
    end

    it "keeps form template answers when the homepage is a permalink to a category" do
      Fabricate(:permalink, url: "old-handbook", category:)
      SiteSetting.documentation_homepage = "/old-handbook"
      SiteSetting.enable_form_templates = true
      form_category = Fabricate(:category, form_template_ids: [Fabricate(:form_template).id])
      sign_in(Fabricate(:user, refresh_auto_groups: true))

      topic_page.visit_topic(source_topic)
      expect(topic_page).to have_topic_title(source_topic.title)
      send_keys("c")
      composer.switch_category(form_category.name)
      composer.fill_title("Getting started with the product")
      composer.fill_form_template_field("input", "Alex Smith")

      click_link "Link to /docs", exact: true

      expect(page).to have_current_path(category.relative_url)
      expect(dialog).to be_closed
      expect(composer).to have_input_title("Getting started with the product")
      expect(page).to have_field("name", with: "Alex Smith")
    end

    it "asks before reloading for a server-only homepage with an unsaved post translation" do
      SiteSetting.documentation_homepage = "/about.json"
      SiteSetting.content_localization_supported_locales = "en|fr"
      SiteSetting.content_localization_enabled = true
      SiteSetting.post_menu += "|addTranslation"
      SiteSetting.post_menu_hidden_items += "|addTranslation"
      sign_in(Fabricate(:admin))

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
      expect(page).to have_current_path("/about.json")
    end

    it "keeps a local homepage inside the forum subfolder" do
      set_subfolder "/forum"
      category.clear_url_cache
      SiteSetting.documentation_homepage = "/about"
      source = Fabricate(:topic_with_op, category:, raw: "[Legacy Docs](/forum/docs)")

      topic_page.visit_topic(source)
      click_link "Legacy Docs"

      expect(page).to have_current_path("/forum/about")
    ensure
      category.clear_url_cache
    end

    it "combines homepage and link parameters and uses the link fragment" do
      SiteSetting.documentation_homepage = "/c/#{category.slug}/#{category.id}?section=team#intro"

      topic_page.visit_topic(source_topic)
      topic_page.find("a[href='/docs?lang=en#guides']").click

      expect(page).to have_current_path(
        %r{/c/#{category.slug}/#{category.id}\?section=team&lang=en#guides\z},
        url: true,
      )
    end

    it "leaves unrelated paths to the normal router" do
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
