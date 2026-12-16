# frozen_string_literal: true

describe "UiKit | DSelect page object by value" do
  fab!(:admin)

  def select_at(identifier)
    PageObjects::Components::UiKit::DSelect.at("[data-identifier='#{identifier}'][data-trigger]")
  end

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
  end

  it "drives selects by value and by name, scoped to each select, across the examples" do
    expect {
      PageObjects::Components::UiKit::DSelect.by_identifier("sg-x'] , [data-content")
    }.to raise_error(ArgumentError, /unsafe DSelect identifier/)

    # Built before the page renders, on the root and on an inner input.
    default_select = select_at("sg-default")
    inner =
      PageObjects::Components::UiKit::DSelect.at(
        "[data-identifier='sg-default'][data-trigger] .d-select__input",
      )
    multi = select_at("sg-multi")

    visit "/styleguide/molecules/select?group=start"

    opened = PageObjects::Components::UiKit::DSelect.by_identifier("sg-multi")
    other = PageObjects::Components::UiKit::DSelect.by_identifier("sg-default")
    opened.open
    expect(opened.options.size).to be > 0
    expect(other.options.size).to eq(0)
    expect(opened.input_focused?).to eq(true)
    expect(other.input_blurred?).to eq(true)
    opened.close

    default_select.select_value("published")
    expect(default_select).to have_selected_value("published")
    expect(default_select).to have_selected_name("Published")
    expect(default_select.value).to eq("published")
    inner.select_name("Archived")
    expect(default_select).to have_selected_value("archived")
    expect(default_select).to have_no_selected_name("Published")
    expect(default_select).to have_option_value("draft")
    expect(default_select).to have_no_option_value("missing")
    expect(default_select).to have_option_name("Scheduled")
    expect(default_select).to have_no_option_name("Missing")
    expect(default_select.option_values).to eq(%w[draft published archived scheduled])
    default_select.search("pub")
    expect(page).to have_css("[data-identifier='sg-default'][data-trigger][aria-expanded='true']")
    default_select.close
    expect(page).to have_css("[data-identifier='sg-default'][data-trigger][aria-expanded='false']")

    multi.select_value("301")
    multi.select_value("305")
    expect(multi).to have_selected_value("301,305")
    expect(multi).to have_selected_name("Hubble Space Telescope,Voyager 1")
    multi.remove("301")
    expect(multi).to have_selected_value("305")
    multi.close
    default_select.select_value("scheduled")
    expect(multi).to have_selected_value("305")

    static = select_at("sg-static")
    static.close
    expect(static.trigger).to match_css("[aria-expanded='false']")
    static.select_value("mentions")
    expect(static).to have_selected_value("mentions")

    # Hooks with punctuation compare literally rather than as selector syntax.
    literal = "both'\"quotes\\and[brackets],"
    multi.remove("305")
    expect(multi).to have_option_value("302")
    page.execute_script(
      "arguments[0].setAttribute('data-value', arguments[1]); arguments[0].setAttribute('data-name', arguments[1]);",
      multi.options.find { |option| option["data-value"] == "302" },
      literal,
    )
    expect(multi).to have_option_name(literal)
    multi.select_name(literal)
    expect(multi).to have_selected_value("302")

    # Negative matchers wait for a value that is still going away.
    page.execute_script(
      "setTimeout(() => arguments[0].setAttribute('data-value', ''), 200);",
      static.trigger,
    )
    expect(static).to have_no_selected_value("mentions")

    visit "/styleguide/molecules/select?group=selection"
    clearable = select_at("sg-clearable")
    expect(clearable).to have_selected_value("303")
    clearable.clear
    expect(clearable).to have_selected_value("")
    toggle = select_at("sg-toggle")
    toggle.search("Matter")
    expect(toggle).to have_option_value("matterhorn")
    expect(toggle).to have_no_option_value("zugspitze")
    toggle.close
    maximum = select_at("sg-maximum")
    maximum.open
    expect(maximum).to have_disabled_option("12")

    visit "/styleguide/molecules/select?group=data"
    # Row 60 of 5,000 is not mounted when the list opens.
    large = select_at("sg-large-list")
    large.select_value(60)
    expect(large).to have_selected_value("60")

    form = PageObjects::Components::FormKit.new("[data-test-select-form] .form-kit")
    expect(form.field("mountain")).to have_value("aconcagua")
    form.field("mountain").select("etna")
    expect(form.field("mountain")).to have_value("etna")
    form.field("mountains").select("Zugspitze")
    expect(form.field("mountains")).to have_value("mont-blanc,zugspitze")
  end

  it "works on mobile", mobile: true do
    visit "/styleguide/molecules/select?group=start"
    default_select = select_at("sg-default")
    default_select.search("arch")
    default_select.select_value("archived")
    expect(default_select).to have_selected_value("archived")
  end
end
