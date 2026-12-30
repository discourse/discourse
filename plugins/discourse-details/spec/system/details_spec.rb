# frozen_string_literal: true

describe "Details button" do
  fab!(:admin)

  let(:composer) { PageObjects::Components::Composer.new }
  let(:rich) { composer.rich_editor }

  it "keeps an empty summary visible and clickable" do
    raw = <<~MD
      [details]
      Hidden content
      [/details]

      [details=Summary]
      Other content
      [/details]
    MD

    post = Fabricate(:post, raw:)

    PageObjects::Pages::Topic.new.visit_topic(post.topic)

    summaries = all(".topic-body .cooked details summary", count: 2, visible: :all)
    heights = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll('.topic-body .cooked details summary'),
        summary => summary.getBoundingClientRect().height)
    JS

    expect(heights.first).to be > 0
    expect(heights.first).to eq(heights.last)

    summaries.first.click
    expect(page).to have_css(".cooked details[open] p", text: "Hidden content")

    summaries.first.click
    expect(page).to have_no_css(".cooked details[open] p", text: "Hidden content")
  end

  context "with rich editor" do
    before { sign_in(admin) }

    it "edits a collapsed summary without toggling either block" do
      visit("/new-topic")
      composer.fill_content(<<~MD).toggle_rich_editor
        [details=First]
        First answer
        [/details]

        [details=Second]
        Second answer
        [/details]
      MD

      rich.find("details p", text: "Second answer").click
      rich.find("summary", text: "Second").click(x: 6, y: 12)
      expect(rich).to have_css("details:not([open]) summary", text: "Second")

      rich.find("details:not([open])").click
      page.send_keys("?")
      expect(rich).to have_css("details:not([open]) summary", text: "Second?")
      expect(rich).to have_css("details[open] p", text: "First answer")

      rich.find("summary", text: "Second?").click(x: 6, y: 12)
      expect(rich).to have_css("details[open] p", text: "Second answer")
    end

    it "uses the text selection for content" do
      visit("/new-topic")
      composer.fill_content("test :+1:").toggle_rich_editor.select_all
      find(".toolbar-menu__options-trigger").click
      find("button[data-name='details']").click

      expect(rich).to have_css(
        "details img.emoji[src=\"/images/emoji/twitter/+1.png?v=#{Emoji::EMOJI_VERSION}\"]",
      )
    end
  end
end
