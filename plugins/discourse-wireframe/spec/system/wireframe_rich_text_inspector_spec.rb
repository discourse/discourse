# frozen_string_literal: true

describe "Wireframe inspector rich-text control" do
  include ThemeScreenshotMarker

  fab!(:admin)

  let(:editor) { PageObjects::Pages::WireframeEditor.new }

  RICH_EDITOR = ".wireframe-inspector-rich-text__editor .wf-rich-text-editor"

  before do
    SiteSetting.wireframe_enabled = true

    theme_dir = File.expand_path("../fixtures/themes/wireframe-rich-text-test-theme", __dir__)
    theme = RemoteTheme.import_theme_from_directory(theme_dir)
    Theme.find(SiteSetting.default_theme_id).child_themes << theme

    sign_in(admin)
  end

  after { Theme.clear_cache! }

  it "mounts an editable rich-text editor in the inspector seeded with the value" do
    visit("/custom")
    editor.enter

    # One click selects the heading; the inspector then shows its fields,
    # including the editable rich-text control for the `text` (richInline) arg.
    find(".d-block-heading").click

    expect(page).to have_css(RICH_EDITOR, text: "Hello world")
  end

  it "updates the canvas while the inspector editor remains focused" do
    visit("/custom")
    editor.enter
    find(".d-block-heading").click

    rich = find(RICH_EDITOR)
    rich.click
    rich.send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "a"])
    rich.send_keys(:backspace)

    expect(page).to have_css("#control-text .form-kit__container-help-text", text: "Required.")
    expect(page).to have_css("#{RICH_EDITOR}:focus")

    rich.send_keys("Changed")
    expect(page).to have_css(".d-block-heading", text: "Changed")
    expect(page).to have_no_css("#control-text .form-kit__container-help-text")
    expect(page).to have_css("#{RICH_EDITOR}:focus")

    rich.send_keys(" in inspector")

    expect(page).to have_css(".d-block-heading", text: "Changed in inspector")
    expect(page).to have_css("#{RICH_EDITOR}:focus")
  end

  it "bolds a selection from the inspector and round-trips to a <strong> on the canvas" do
    visit("/custom")
    editor.enter
    find(".d-block-heading").click

    rich = find(RICH_EDITOR)
    rich.click
    rich.send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "a"])
    find(".wireframe-inspector-rich-text__btn[aria-label='Bold']").click

    expect(page).to have_css(".d-block-heading strong", text: "Hello world")
  end
end
