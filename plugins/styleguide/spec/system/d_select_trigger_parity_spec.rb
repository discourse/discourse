# frozen_string_literal: true

# The hero puts a single-select, a multi-select and a static select in one row, which is the
# arrangement that shows whether they read as one system. The assertions below are equalities
# rather than absolute figures, so they survive a change to the type scale or the field padding
# and only fail when the variants stop agreeing with each other.
describe "UiKit | DSelect trigger parity" do
  fab!(:admin)

  before do
    SiteSetting.styleguide_enabled = true
    SiteSetting.navigation_menu = "sidebar"
    sign_in(admin)
    visit "/styleguide/molecules/select?group=start"
    expect(page).to have_css("[data-identifier='sg-hero-spacecraft'][data-trigger]")
  end

  def trigger_height(identifier)
    page.evaluate_script(
      "document.querySelector(\"[data-identifier='#{identifier}'][data-trigger]\")" \
        ".getBoundingClientRect().height",
    ).to_f
  end

  # A chip carried vertical padding the single-select had no equivalent of, and because no
  # trigger variant declares a height the difference passed straight through to the field. A chip
  # and the query input beside it are the same kind of thing, so they read at the same size.
  it "gives every trigger variant one height, and chips and trigger text one size" do
    heights = %w[sg-hero-spacecraft sg-hero-birds sg-hero-tracking].map { |id| trigger_height(id) }

    expect(heights.max - heights.min).to be < 1.0,
    "trigger heights differ by #{(heights.max - heights.min).round(2)}px: #{heights.inspect}"

    expect(font_size("[data-identifier='sg-hero-birds'] .d-select__chip")).to eq(
      font_size("[data-identifier='sg-hero-tracking'][data-trigger]"),
    )
  end

  # A category badge brings a smaller size of its own for running text, which must not survive
  # into a trigger.
  it "sizes a held category badge like the trigger's own text" do
    Fabricate(:category, name: "Parity check")
    visit "/styleguide/molecules/select?group=recipes"
    trigger = "[data-recipe='category'] [data-trigger]"

    find(trigger).click
    find("[role='option']", text: "Parity check").click
    # The badge shows at rest; while the field has focus it holds an editable label instead.
    page.send_keys(:tab)
    expect(page).to have_css("#{trigger} .badge-category__wrapper")

    expect(font_size("#{trigger} .badge-category__wrapper")).to eq(font_size(trigger))
  end

  def font_size(selector)
    page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).fontSize")
  end
end
