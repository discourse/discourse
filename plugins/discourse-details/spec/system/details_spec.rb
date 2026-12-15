# frozen_string_literal: true

describe "Details button" do
  fab!(:admin)

  let(:composer) { PageObjects::Components::Composer.new }
  let(:rich) { composer.rich_editor }

  context "with rich editor" do
    before { sign_in(admin) }

    it "toggles the details body when clicking the caret" do
      visit("/new-topic")
      composer.fill_content("Intro\n\n[details=Question]\nAnswer\n[/details]").toggle_rich_editor

      # The caret is a pseudo-element. A centered click would edit the summary.
      rich.find("details p", text: "Answer").click
      rich.find("summary").click(x: 6, y: 12)
      expect(rich).to have_no_css("details p", text: "Answer")

      rich.find("p", text: "Intro").click
      rich.find("summary").click(x: 6, y: 12)
      expect(rich).to have_css("details p", text: "Answer")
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
