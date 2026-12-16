# frozen_string_literal: true

# Rendering tests mount rows without real heights or scrolling, so windowing, a paged source
# revealing under a scrolled viewport, and a sticky row are checked here.
describe "UiKit | DSelect scrolling" do
  fab!(:admin)

  let(:sticky_select) { PageObjects::Components::StickySelectExample.new }

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
  end

  it "windows a huge list, keeps a paged source's viewport, and pins a sticky row" do
    visit "/styleguide/molecules/select?group=data"

    large = PageObjects::Components::UiKit::DSelect.by_identifier("sg-large-list")
    large.open
    expect(page).to have_css(large.option_selector)
    expect(large.max_loaded_index).to be < 50
    expect(large.options.first[:"aria-setsize"]).to eq("5000")

    large.press_in_controller(:page_down)
    paged_down = large.active_index_after_change(nil)
    expect(paged_down).to be > 0
    large.press_in_controller(:page_up)
    expect(large.active_index_after_change(paged_down)).to be < paged_down

    page_offset = page.evaluate_script("window.scrollY")
    expect(large.reveal_to_index(299)).to be >= 299
    expect(page.evaluate_script("window.scrollY")).to eq(page_offset)

    deep_option = page.all(large.option_selector).last
    chosen = deep_option.text
    deep_option.click
    expect(page).to have_no_css(large.in_panel("[role='listbox']"))
    large.open
    expect(page).to have_css("#{large.option_selector}[aria-selected='true']", text: chosen)
    expect(large.list_scroll_top).to be > 0
    large.close

    # A reveal appends rows below the viewport; it must not jump back to the top.
    paged = PageObjects::Components::UiKit::DSelect.by_identifier("sg-paged")
    paged.open
    expect(page).to have_css(paged.option_selector, wait: 10)
    paged.scroll_listbox_to_bottom
    offsets =
      Array.new(8) do
        sleep 0.15
        paged.list_scroll_top
      end
    expect(offsets).to all(be > 0), "the viewport jumped to the top: #{offsets.inspect}"
    paged.close

    visit "/styleguide/molecules/select?group=content"
    sticky_select.open_trigger
    first_topic = sticky_select.first_topic_label
    sticky_select.scroll_listbox_to_bottom
    expect(sticky_select).to have_visible_suggestion
    expect(sticky_select).to have_opaque_suggestion
    sticky_select.choose_suggestion
    expect(sticky_select).to have_no_listbox
    expect(sticky_select).to have_selected_topic(first_topic)
  end
end
