# frozen_string_literal: true

describe "Topic page" do
  fab!(:topic)
  fab!(:admin)

  before { Fabricate(:post, topic: topic, cooked: <<~HTML) }
    <h2 dir="ltr" id="toc-h2-testing" data-d-toc="toc-h2-testing" class="d-toc-post-heading">
      <a name="toc-h2-testing" class="anchor" href="#toc-h2-testing" aria-label="Heading link">x</a>
      Testing
    </h2>
    <p id="test-last-cooked-paragraph">Lorem ipsum dolor sit amet, consectetur adipiscing elit. Nunc convallis volutpat risus. Nulla ac faucibus quam, quis cursus lorem. Sed rutrum eget nunc sed accumsan. Vestibulum feugiat mi vitae turpis tempor dignissim.</p>
    HTML

  context "with participants and a code block" do
    fab!(:participant, :user)

    let(:topic_map) { PageObjects::Components::TopicMap.new }

    before do
      Fabricate.times(2, :post, topic:, user: participant)
      Fabricate(:post, topic:, raw: "```\necho \"hello world\"\n```")
    end

    it "decorates the topic and allows TOC anchor navigation" do
      visit("/t/#{topic.slug}/#{topic.id}")

      expect(page).to have_css(".codeblock-button-wrapper")

      page.send_keys(:tab)
      topic_map.focus_first_summary_avatar
      expect(topic_map).to have_inset_summary_avatar_focus_outline

      find("#toc-h2-testing .anchor", visible: :all).click

      expect(page).to have_current_path(
        %r{/t/#{topic.slug}/#{topic.id}(/\d+)?#toc-h2-testing},
        url: true,
      )
    end
  end

  context "when printing with the sidebar enabled" do
    let(:topic_page) { PageObjects::Pages::Topic.new }

    it "uses the full content width and hides navigation" do
      SiteSetting.navigation_menu = "sidebar"
      sign_in(admin)
      topic_page.visit_topic(topic)
      expect(topic_page).to have_sidebar_navigation

      page.driver.with_browser_page do |browser_page|
        session = browser_page.context.new_cdp_session(browser_page)
        session.send_message("Emulation.setEmulatedMedia", params: { media: "print" })

        expect(topic_page).to have_full_width_main_content
        expect(topic_page).to have_print_navigation_hidden
      ensure
        begin
          session&.send_message("Emulation.setEmulatedMedia", params: { media: "" })
        ensure
          session&.detach
        end
      end
    end
  end

  context "with links to an anchor in another topic" do
    fab!(:source_topic, :topic)

    before do
      filler = (1..40).map { |i| "<p>Filler paragraph #{i}</p>" }.join
      topic.first_post.update!(cooked: <<~HTML)
        #{filler}
        <a name="deep-anchor"></a>
        <h2 id="deep-heading">Deep heading</h2>
      HTML
      Fabricate(:post, topic: source_topic, cooked: <<~HTML)
        <p><a class="slugged-link" href="/t/#{topic.slug}/#{topic.id}#deep-anchor">slugged</a></p>
        <p><a class="slugless-link" href="/t/#{topic.id}#deep-anchor">slugless</a></p>
      HTML
    end

    def expect_anchor_in_view
      expect(page).to have_current_path(%r{/t/#{topic.slug}/#{topic.id}#deep-anchor}, url: true)
      expect(page).to have_css("#deep-heading")
      top =
        page.evaluate_script("document.querySelector('#deep-heading').getBoundingClientRect().top")
      height = page.evaluate_script("window.innerHeight")
      expect(top).to be_between(0, height)
    end

    it "keeps the anchor in the URL and scrolls to it, including through the slugless redirect" do
      visit("/t/#{source_topic.slug}/#{source_topic.id}")

      find("a.slugged-link").click

      expect_anchor_in_view

      page.go_back
      find("a.slugless-link").click

      expect_anchor_in_view
    end
  end

  context "with a subfolder setup" do
    before { set_subfolder "/forum" }

    it "allows TOC anchor navigation" do
      visit("/forum/t/#{topic.slug}/#{topic.id}")

      find("#toc-h2-testing .anchor", visible: :all).click

      expect(page).to have_current_path(
        %r{/forum/t/#{topic.slug}/#{topic.id}#toc-h2-testing},
        url: true,
      )
    end
  end

  context "with left-to-right content on a right-to-left site", mobile: true do
    fab!(:ltr_post) { Fabricate(:post, topic:, raw: <<~RAW) }
      > An English quote

      ```
      echo "hello world"
      ```
    RAW

    let(:topic_page) { PageObjects::Pages::Topic.new }
    let(:ltr_content_post) { PageObjects::Components::Post.new(ltr_post.post_number) }

    before do
      SiteSetting.default_locale = "ar"
      SiteSetting.support_mixed_text_direction = true
    end

    it "places the quote border and code copy padding on the content's own sides" do
      topic_page.visit_topic(topic)

      expect(ltr_content_post).to have_ltr_quote_border_in_rtl_interface
      expect(ltr_content_post).to have_ltr_code_copy_padding_in_rtl_interface
    end
  end
end
