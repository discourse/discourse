# frozen_string_literal: true

describe "Composer - ProseMirror - code block previews" do
  include_context "with prosemirror editor"

  fab!(:theme)

  let(:toolbar) { PageObjects::Components::ComposerPreviewToolbar.new }

  before do
    theme.set_field(
      target: :extra_js,
      type: :js,
      name: "discourse/api-initializers/register-code-block-preview.gjs",
      value: <<~JS,
        import { apiInitializer } from "discourse/lib/api";

        const Preview = <template>
          <div class="test-code-block-preview">rendered {{@source}}</div>
        </template>;

        export default apiInitializer((api) => {
          api.registerRichEditorExtension({
            codeBlockPreviews: { mermaid: Preview },
          });
        });
      JS
    )
    theme.save!
    SiteSetting.default_theme_id = theme.id
  end

  def compose_preview_between_paragraphs
    open_composer
    composer.type_content("before\n\n")
    composer.type_content("```hidden source")

    expect(rich).to have_css("pre code", text: "hidden source")

    # a registered preview's language is offered by the selector even though
    # highlight.js does not know it
    rich.find("pre .code-language-select").find("option", text: "mermaid").select_option

    toolbar.click_show_preview

    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")
    expect(rich).to have_no_css("pre")

    composer.send_keys(:down)
    composer.type_content("after")
    rich.find("p", text: "after") # settle before measuring drag targets
  end

  def center_of(selector, text: nil)
    rich.find(selector, text: text).evaluate_script(
      "(({ x, y, width, height }) => [x + width / 2, y + height / 2])(this.getBoundingClientRect())",
    )
  end

  # while the block previews, its source has no DOM a selection could enter:
  # a selection swept across it must take the block whole, never place text
  # inside the hidden source
  it "keeps a mouse-drag selection out of the hidden source" do
    compose_preview_between_paragraphs

    from_x, from_y = center_of("p", text: "before")
    over_x, over_y = center_of(".test-code-block-preview")
    to_x, to_y = center_of("p", text: "after")

    page.driver.with_browser_page do |browser_page|
      browser_page.mouse.move(from_x, from_y)
      browser_page.mouse.down
      browser_page.mouse.move(over_x, over_y, steps: 5)
      browser_page.mouse.move(to_x, to_y, steps: 5)
      browser_page.mouse.up
    end

    composer.type_content("REPLACED")
    composer.toggle_rich_editor

    value = composer.composer_input.value
    expect(value).to include("REPLACED")
    expect(value).not_to include("hidden source")
    expect(value).not_to include("```")
    expect(value).not_to include("\n")
  end

  it "offers the opposite toolbar action after switching faces on mobile", mobile: true do
    open_composer
    composer.type_content("```hidden source")
    rich.find("pre .code-language-select").find("option", text: "mermaid").select_option

    page.find("button.composer-preview-toolbar__show-preview").click
    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")

    page.find("button.composer-preview-toolbar__show-source").click
    expect(rich).to have_css("pre code", text: "hidden source")
    expect(page).to have_css("button.composer-preview-toolbar__show-preview")
  end

  it "lets the author type after the last preview when reopening a reply" do
    first_post = Fabricate(:post)
    reply =
      Fabricate(
        :post,
        topic: first_post.topic,
        user: current_user,
        raw: "```mermaid\nhidden source\n```",
      )
    visit reply.url
    PageObjects::Components::Post.new(reply.post_number).edit

    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")
    composer.send_keys("Appended text")
    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")
    expect(rich).to have_css("p", text: "Appended text")

    composer.toggle_rich_editor
    expect(composer).to have_value("```mermaid\nhidden source\n```\n\nAppended text")
  end

  def edit_preview_reply(markdown)
    first_post = Fabricate(:post)
    reply = Fabricate(:post, topic: first_post.topic, user: current_user, raw: markdown)
    visit reply.url
    PageObjects::Components::Post.new(reply.post_number).edit
    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")
  end

  def put_caret_at_start_of(selector, text)
    rich.find(selector, exact_text: text).execute_script(<<~JS)
      this.closest(".ProseMirror").focus();
      window.getSelection().collapse(this.firstChild, 0);
    JS
  end

  it "undoes a heading shortcut before selecting the preview above it" do
    edit_preview_reply("```mermaid\nhidden source\n```\n\nbelow\n\nlater")
    put_caret_at_start_of("p", "below")

    composer.send_keys("# ")
    expect(rich).to have_css("h1", exact_text: "below")

    composer.send_keys(:backspace)
    expect(rich).to have_css("p", exact_text: "# below")
    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")
  end

  it "converts a heading to a paragraph before selecting the preview above it" do
    edit_preview_reply("```mermaid\nhidden source\n```\n\n# below")
    put_caret_at_start_of("h1", "below")

    composer.send_keys(:backspace)
    expect(rich).to have_css("p", exact_text: "below")
    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")
  end

  def select_preview_and_start_of_paragraph(direction)
    rich.find("p", exact_text: "below").execute_script(<<~JS, direction.to_s)
      const editor = this.closest(".ProseMirror");
      editor.focus();
      const preview = editor.querySelector(".composer-code-block-preview-node");
      const before = [preview, 0];
      const after = [this.firstChild, 3];
      const [anchor, head] = arguments[0] === "forward" ? [before, after] : [after, before];
      window.getSelection().setBaseAndExtent(...anchor, ...head);
    JS
  end

  def expect_copied_preview_and_start_of_paragraph
    cdp.write_clipboard("")
    page.send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "c"])
    expect(cdp.read_clipboard).to eq("hidden source\n\nbel")
  end

  it "copies and deletes a forward range across the first preview" do
    edit_preview_reply("```mermaid\nhidden source\n```\n\nbelow")
    cdp.allow_clipboard
    select_preview_and_start_of_paragraph(:forward)

    expect_copied_preview_and_start_of_paragraph

    page.send_keys(:delete)
    expect(rich).to have_no_css(".test-code-block-preview")
    expect(rich).to have_css("p", exact_text: "ow")
  end

  it "extends a forward range across the first preview with Shift+Right" do
    edit_preview_reply("```mermaid\nhidden source\n```\n\nbelow\n\nlater")
    cdp.allow_clipboard
    select_preview_and_start_of_paragraph(:forward)
    expect_copied_preview_and_start_of_paragraph

    page.send_keys(%i[shift right])
    cdp.write_clipboard("")
    page.send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "c"])
    expect(cdp.read_clipboard).to eq("hidden source\n\nbelo")
  end

  it "selects the preview before Shift+Backspace can join the following paragraph" do
    edit_preview_reply("```mermaid\nhidden source\n```\n\nbelow")
    put_caret_at_start_of("p", "below")

    page.send_keys(%i[shift backspace])

    expect(rich).to have_css(".composer-code-block-preview-node.ProseMirror-selectednode")
    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")
    expect(rich).to have_css("p", exact_text: "below")
  end

  it "keeps the language picker above the source scrollport" do
    edit_preview_reply("```mermaid\nhidden source\n```")
    rich.find(".test-code-block-preview").click
    toolbar.click_show_source

    picker_is_inside = rich.find(".code-language-select").evaluate_script(<<~JS)
      ((pre) => this.getBoundingClientRect().top >= pre.getBoundingClientRect().top)(this.closest("pre"))
    JS
    expect(picker_is_inside).to eq(true)
  end

  it "copies and backspaces a backward range across the first preview" do
    edit_preview_reply("```mermaid\nhidden source\n```\n\nbelow")
    cdp.allow_clipboard
    select_preview_and_start_of_paragraph(:backward)

    expect_copied_preview_and_start_of_paragraph

    page.send_keys(:backspace)
    expect(rich).to have_no_css(".test-code-block-preview")
    expect(rich).to have_css("p", exact_text: "ow")

    page.send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "z"])
    expect(rich).to have_css(".test-code-block-preview", text: "hidden source")
    expect(rich).to have_css("p", exact_text: "below")
    expect_copied_preview_and_start_of_paragraph
  end

  it "keeps a shift-click range selection out of the hidden source" do
    compose_preview_between_paragraphs

    rich.find("p", text: "before").click
    rich.find("p", text: "after").click(:shift)

    composer.send_keys(:backspace)
    composer.toggle_rich_editor

    value = composer.composer_input.value
    expect(value).not_to include("hidden source")
    expect(value).not_to include("```")
    expect(value).not_to include("\n")
  end

  it "replaces the whole block within a select-all" do
    compose_preview_between_paragraphs

    composer.select_all
    composer.type_content("REPLACED")
    composer.toggle_rich_editor

    expect(composer).to have_value("REPLACED")
  end
end
