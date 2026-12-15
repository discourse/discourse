# frozen_string_literal: true

# Real-browser coverage for a windowed DSelect client list: what the rendering tests cannot
# prove is that a real scroll container, over the real windowing engine, reaches the true tail
# of a huge list, pages the cursor without dangling, and reopens on a selection far below the
# fold.
#
# The list is windowed, so counting mounted `[role=option]` elements measures the window, not
# the list. The extent reached is the highest absolute `data-index` mounted after scrolling.
#
# It lives in the styleguide plugin because the styleguide's large-list example (5000 client
# options) is the only rendered `DSelect` with more options than a single window.
describe "UiKit | DSelect windowed client list" do
  fab!(:admin)

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
  end

  it "windows a huge list, pages through it, and reopens on a deep selection" do
    visit "/styleguide/molecules/select?group=limits"
    combobox = PageObjects::Components::UiKit::DSelect.by_identifier("sg-large-list")

    combobox.open
    expect(page).to have_css(combobox.option_selector, wait: 20)

    # With nothing held the list opens at the top, onto a small slice of the list.
    expect(combobox.list_scroll_top).to eq(0)
    expect(combobox.max_loaded_index).to be < 50
    # The set size a screen reader hears is the real total, not the rendered window.
    expect(combobox.options.first[:"aria-setsize"]).to eq("5000")
    expect(combobox.narrow_hint?).to eq(false)

    # PageDown jumps past the mounted window: the reconcile scrolls the target in and lands the
    # cursor on it. `active_index_after_change` returns nil for a dangling id and times out if
    # the cursor never moves, so a returned index proves the jump landed on a mounted option.
    combobox.press_in_controller(:page_down)
    paged_down = combobox.active_index_after_change(nil)
    expect(paged_down).to be > 0
    combobox.press_in_controller(:page_down)
    paged_further = combobox.active_index_after_change(paged_down)
    expect(paged_further).to be > paged_down
    combobox.press_in_controller(:page_up)
    expect(combobox.active_index_after_change(paged_further)).to be < paged_further

    # Scrolling the window mounts deeper rows, and scrolls the listbox rather than the page.
    page_offset = page.evaluate_script("window.scrollY")
    expect(combobox.reveal_to_index(49)).to be >= 49
    expect(combobox.reveal_to_index(99)).to be >= 99
    expect(page.evaluate_script("window.scrollY")).to eq(page_offset)
    expect(combobox.list_scroll_top).to be > 0

    # No render cap bounds a client list: scrolling reaches its true last row, and no
    # keep-filtering hint ever appears.
    expect(combobox.reveal_to_index(4999)).to eq(4999)
    expect(combobox.narrow_hint?).to eq(false)

    # A selection far below the fold is invisible to a seed that only sees mounted rows, so
    # reopening must scroll to it. Both halves matter: the offset proves the list moved, and the
    # mounted row proves it moved to the right place.
    deep_option = page.all(combobox.option_selector).last
    chosen = deep_option.text
    deep_option.click
    expect(page).to have_no_css(combobox.in_panel("[role='listbox']"))
    combobox.open
    expect(page).to have_css(combobox.option_selector, wait: 20)
    expect(combobox.list_scroll_top).to be > 0
    expect(page).to have_css("#{combobox.option_selector}[aria-selected='true']", text: chosen)

    # A new query restarts the window at the top rather than holding the scrolled position.
    combobox.search("Option 1")
    expect(combobox.max_loaded_index).to be < 50
    expect(combobox.narrow_hint?).to eq(false)
  end

  # The short-list half of the reveal, and a different mechanism: every row is mounted here, so
  # the cursor CAN see the selection; the list must still open scrolled to it. Fifteen locales
  # against a viewport of roughly nine, so a selection near the end is off screen.
  it "opens scrolled to the selection when every row is mounted" do
    visit "/styleguide/molecules/select?group=appearance"
    combobox = PageObjects::Components::UiKit::DSelect.by_identifier("sg-icon")

    # A static trigger, so the option is clicked straight out of the list.
    combobox.open_trigger
    expect(page).to have_css(combobox.option_selector, wait: 10)
    find(combobox.option_selector, text: "Türkçe").click
    expect(page).to have_no_css(combobox.in_panel("[role='listbox']"))

    combobox.open_trigger
    expect(page).to have_css(combobox.option_selector, wait: 10)
    expect(combobox.list_scroll_top).to be > 0
  end
end
