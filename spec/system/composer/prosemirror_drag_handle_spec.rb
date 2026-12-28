# frozen_string_literal: true

RSpec.describe "Composer - ProseMirror - Block drag handle" do
  include_context "with prosemirror editor"

  it "continues typing at the original caret after dismissing block actions" do
    open_composer
    composer.type_content("Hello there!")
    composer.send_keys(:left)
    composer.send_keys(%i[alt enter])
    expect(page).to have_css(".composer-node-menu__duplicate")
    page.send_keys(:escape)
    expect(page).to have_no_css(".composer-node-menu__duplicate")
    page.send_keys(" again")

    expect(composer).to have_rich_editor_blocks("Hello there again!")
  end

  it "resumes typing inside the paragraph moved by keyboard" do
    open_composer
    composer.type_content("First line\nSecond line!")
    composer.send_keys(:left)
    composer.send_keys(%i[alt enter])
    find(".composer-node-menu__move-up").click
    expect(page).to have_no_css(".composer-node-menu")
    page.send_keys(" moved")

    expect(composer).to have_rich_editor_blocks("Second line moved!", "First line")
  end

  it "keeps the block handle beside the active line on touch devices", mobile: true do
    open_composer
    composer.type_content("A paragraph with enough words to wrap across several lines on a phone.")
    rich.find("p").click
    expect(page).to have_css(".composer-drag-handle.--touch.--visible")
    handle = find(".composer-drag-handle")
    bounds = handle.native.bounding_box
    paragraph = rich.find("p").native.bounding_box
    expect(bounds["width"]).to be >= 44
    expect(bounds["height"]).to be >= 44
    expect(paragraph["x"] + paragraph["width"]).to be <= bounds["x"]
    handle.click
    expect(page).to have_css(".composer-node-menu__duplicate")
  end

  it "moves a paragraph by touch", mobile: true do
    open_composer
    composer.type_content("Alpha\nBeta\nGamma")
    rich.find("p", text: "Alpha").click
    grip = find(".composer-drag-handle.--touch.--visible").native.bounding_box
    row = rich.find("p", text: "Gamma").native.bounding_box
    page.driver.with_browser_page do |browser|
      browser.touchscreen.drag(
        from: {
          x: grip["x"] + grip["width"] / 2,
          y: grip["y"] + grip["height"] / 2,
        },
        to: {
          x: row["x"] + row["width"] / 2,
          y: row["y"] + row["height"] - 1,
        },
      )
    end

    expect(composer).to have_rich_editor_blocks("Beta", "Gamma", "Alpha")
  end

  it "keeps the handle instructions accessible without covering the text" do
    open_composer
    composer.type_content("First paragraph")
    rich.find("p").hover
    handle = find(".composer-drag-handle.--visible")
    handle.hover
    expect(handle["aria-label"]).to eq(I18n.t("js.composer.node.handle"))
    expect(handle["aria-keyshortcuts"]).to include("Alt+Enter")
    expect(handle["title"]).to be_blank
    expect(page).to have_no_css(".fk-d-tooltip__content")
    handle.click
    expect(page).to have_css(".composer-node-menu__duplicate")
    expect(page).to have_no_css(".fk-d-tooltip__content")
  end

  it "cancels an in-progress drag with Escape without moving the block" do
    open_composer
    composer.type_content("First paragraph\nSecond paragraph")

    composer.drag_rich_editor_block(source: "First paragraph", after: "Second paragraph") do
      expect(page).to have_css(".composer-drag-handle__preview", text: "First paragraph")
      page.send_keys(:escape)
      expect(page).to have_no_css(".composer-drag-handle__preview")
    end

    expect(composer).to have_rich_editor_blocks("First paragraph", "Second paragraph")
    expect(page).to have_no_css(".composer-node-menu")
  end

  it "lets the user reorder blocks by dragging their handle" do
    open_composer
    composer.type_content("First paragraph\n\nSecond paragraph\n\nThird paragraph")

    composer.drag_rich_editor_block(source: "Second paragraph", after: "Third paragraph") do
      expect(composer).to have_dragging_rich_editor_block
      expect(composer).to have_rich_editor_drop_indicator
    end

    expect(composer).to have_rich_editor_blocks(
      "First paragraph",
      "Third paragraph",
      "Second paragraph",
    )
  end

  it "lets the user reorder nested list items without flattening them" do
    open_composer
    composer.type_content("* Parent\nFirst nested")
    composer.send_keys(:tab)
    composer.type_content("\nSecond nested")

    expect(composer).to have_nested_list_items("First nested", "Second nested")

    composer.drag_rich_editor_block(source: "First nested", after: "Second nested")

    expect(composer).to have_nested_list_items("Second nested", "First nested")
  end
end
