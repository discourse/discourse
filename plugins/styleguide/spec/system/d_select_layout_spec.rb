# frozen_string_literal: true

# Real-browser layout checks: overflow, matching trigger sizes and overlay widths only show up
# with real CSS. The assertions compare boxes with each other rather than with absolute figures,
# so they survive a change to the type scale or the field padding.
describe "UiKit | DSelect page layout" do
  fab!(:admin)

  # Every group, because a single wide example in any one of them pushes the whole page out.
  GROUPS = %w[start data appearance content selection keyboard list extensions showcases]

  # A couple of pixels of rounding is not a layout bug; a cut-off column is.
  TOLERANCE = 2

  before do
    SiteSetting.styleguide_enabled = true
    SiteSetting.navigation_menu = "sidebar"
    sign_in(admin)
  end

  def measure(selector, property = "width")
    page.evaluate_script(<<~JS)
      (function () {
        const el = document.querySelector(#{selector.to_json});
        if (!el) {
          return -1;
        }
        return #{property == "fontSize" ? "getComputedStyle(el).fontSize" : "el.getBoundingClientRect().#{property}"};
      })()
    JS
  end

  def horizontal_overflow
    page.evaluate_script(
      "document.documentElement.scrollWidth - document.documentElement.clientWidth",
    )
  end

  it "fits every group, sizes the triggers alike and lines the overlay up with its trigger" do
    resize_window(width: 1000) do
      GROUPS.each do |group|
        visit "/styleguide/molecules/select?group=#{group}"
        expect(page).to have_css("[data-test-styleguide-group='#{group}']")
        expect(horizontal_overflow).to be <= TOLERANCE,
        "the #{group} group overflows by #{horizontal_overflow}px"
      end
    end

    visit "/styleguide/molecules/select?group=start"
    expect(page).to have_css("[data-identifier='sg-hero-spacecraft'][data-trigger]")
    heights =
      %w[sg-hero-spacecraft sg-hero-birds sg-hero-tracking].map do |id|
        measure("[data-identifier='#{id}'][data-trigger]", "height").to_f
      end
    expect(heights.max - heights.min).to be < 1.0, "trigger heights differ: #{heights.inspect}"
    birds = PageObjects::Components::UiKit::DSelect.by_identifier("sg-hero-birds")
    chip = birds.chip_element(birds.chips.first.value)
    expect(chip.evaluate_script("getComputedStyle(this).fontSize")).to eq(
      measure("[data-identifier='sg-hero-tracking'][data-trigger]", "fontSize"),
    )

    # The overlay carries an inline matched width and a max-width; the cap once won, so a wide
    # field opened a narrower dropdown.
    visit "/styleguide/molecules/select?group=content"
    # A typeahead shows its selection block beside the input while it isn't focused.
    expect(PageObjects::Components::UiKit::DSelect.by_identifier("sg-selection")).to have_label(
      "Hubble Space Telescope",
    )
    grouped = PageObjects::Components::UiKit::DSelect.by_identifier("sg-grouped")
    grouped.open
    expect(grouped).to have_option("mont-blanc")
    trigger = measure("[data-identifier='sg-grouped'][data-trigger]").to_f
    content = measure("[data-identifier='sg-grouped'][data-content]").to_f
    width = "this.getBoundingClientRect().width"
    option = grouped.option_element("mont-blanc").evaluate_script(width).to_f
    listbox = grouped.listbox.evaluate_script(width).to_f
    expect((content - trigger).abs).to be < 1.0, "content #{content} vs trigger #{trigger}"
    expect((option - listbox).abs).to be < 1.0, "option #{option} vs listbox #{listbox}"

    # A category badge brings a smaller size of its own for running text, which must not
    # survive into a trigger.
    Fabricate(:category, name: "Parity check")
    visit "/styleguide/molecules/select?group=recipes"
    category = "[data-recipe='category'] [data-trigger]"
    PageObjects::Components::UiKit::DSelect.at(category).select_by_name("Parity check")
    # The badge shows at rest; while the field has focus it holds an editable label instead.
    page.send_keys(:tab)
    expect(page).to have_css("#{category} .badge-category__wrapper")
    expect(measure("#{category} .badge-category__wrapper", "fontSize")).to eq(
      measure(category, "fontSize"),
    )
  end
end
