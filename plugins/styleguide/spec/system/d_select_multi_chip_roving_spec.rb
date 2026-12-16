# frozen_string_literal: true

# Real-browser coverage for the core ui-kit `DSelect` multi-select chip arrow-roving. The
# qunit tests (d-select/multi-input-test.gjs) can't reproduce two things a keyboard user
# actually relies on: the browser's NATIVE activation of a focused button on Enter/Space (a
# synthetic keydown never fires the click), and the real Tab order.
#
# System tests need a real rendered page, and the styleguide's multi `DSelect` example is the
# only one that exists today — so this lives in the styleguide plugin for now. Move it to a
# core `spec/system` once a real core consumer renders `DSelect @multiple`. The page object it
# drives (`PageObjects::Components::UiKit::DSelect`) is core-owned and reusable.
describe "UiKit | DSelect multi-select chip roving" do
  fab!(:admin)

  let(:combobox) { PageObjects::Components::UiKit::DSelect.by_identifier("sg-multi") }

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
    visit "/styleguide/molecules/select?group=start"
    expect(page).to have_css("[data-identifier='sg-multi'][data-trigger].--multiple")
  end

  # Seeds three chips via the typeahead, leaving focus in the input.
  def add_three_chips
    combobox.add("Hubble Space Telescope")
    combobox.add("James Webb Space Telescope")
    combobox.add("Voyager 1")
    expect(combobox.chips.size).to eq(3)
  end

  it "moves between chips by arrow keys and removes them by keyboard, as one journey" do
    add_three_chips

    # Every remove button is out of the tab order — the input is the sole tab stop.
    expect(combobox.remove_button_tabindexes).to eq(%w[-1 -1 -1])

    # The multi overlay stays open across adds. float-kit owns Escape (document-level
    # capture): from a chip it closes the menu, and focus stays on the chip.
    expect(combobox).to have_listbox
    combobox.focus_input
    combobox.press(:left)
    combobox.press(:escape)
    expect(combobox).to have_no_listbox
    expect(combobox.focused_chip_label).to eq("Voyager 1")

    # ArrowDown is the reopen gesture: jump to the input and open the options.
    combobox.press(:down)
    expect(combobox).to have_listbox
    expect(combobox.input_focused?).to eq(true)

    combobox.focus_input
    # ArrowLeft at the start of the (empty) query enters the chip nearest the input.
    combobox.press(:left)
    expect(combobox.focused_chip_label).to eq("Voyager 1")

    combobox.press(:left)
    expect(combobox.focused_chip_label).to eq("James Webb Space Telescope")

    combobox.press(:left)
    expect(combobox.focused_chip_label).to eq("Hubble Space Telescope")

    # ArrowLeft at the far (left) edge stays put.
    combobox.press(:left)
    expect(combobox.focused_chip_label).to eq("Hubble Space Telescope")

    # ArrowRight walks back toward the input and steps off its edge into the input.
    combobox.press(:right)
    expect(combobox.focused_chip_label).to eq("James Webb Space Telescope")
    combobox.press(:right)
    expect(combobox.focused_chip_label).to eq("Voyager 1")
    combobox.press(:right)
    expect(combobox.input_focused?).to eq(true)

    # Enter is the button's NATIVE activation — the case a synthetic keydown can't cover.
    combobox.press(:left)
    expect(combobox.focused_chip_label).to eq("Voyager 1")
    combobox.press(:enter)
    expect(combobox.chip_labels).to eq(["Hubble Space Telescope", "James Webb Space Telescope"])
    expect(combobox.input_focused?).to eq(true)

    # Backspace removes a focused chip and moves focus to the previous chip (Primer behavior).
    combobox.add("Voyager 1")
    combobox.focus_input
    combobox.press(:left)
    combobox.press(:left)
    expect(combobox.focused_chip_label).to eq("James Webb Space Telescope")
    combobox.press(:backspace)
    expect(combobox.chip_labels).to eq(["Hubble Space Telescope", "Voyager 1"])
    expect(combobox.focused_chip_label).to eq("Hubble Space Telescope")

    combobox.focus_input
    combobox.press(:left)
    combobox.press(:delete)
    expect(combobox.chip_labels).to eq(["Hubble Space Telescope"])

    # Removing the last chip by keyboard returns focus to the input.
    combobox.focus_input
    combobox.press(:left)
    combobox.press(:backspace)
    expect(combobox.chips.size).to eq(0)
    expect(combobox.input_focused?).to eq(true)
  end
end
