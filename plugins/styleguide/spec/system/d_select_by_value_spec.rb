# frozen_string_literal: true

# Drives styleguide DSelects through the value-based page object API that flag-on specs use,
# built from a plain root selector rather than `by_identifier`.
describe "UiKit | DSelect page object by value" do
  fab!(:admin)

  def select_at(identifier)
    PageObjects::Components::UiKit::DSelect.at("[data-identifier='#{identifier}'][data-trigger]")
  end

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
  end

  it "drives the start examples by value and by name, each scoped to its own select" do
    visit "/styleguide/molecules/select?group=start"
    default_select = select_at("sg-default")
    multi = select_at("sg-multi")

    # A page object built by identifier reads only its own overlay. Other specs open one select
    # at a time, so a document-global selector and a scoped one would both pass there.
    opened = PageObjects::Components::UiKit::DSelect.by_identifier("sg-multi")
    other = PageObjects::Components::UiKit::DSelect.by_identifier("sg-default")
    opened.open
    expect(opened.options.size).to be > 0
    expect(opened.listbox).to be_present
    expect(other.options.size).to eq(0)
    expect(other.narrow_hint?).to eq(false)
    expect(opened.input_focused?).to eq(true)
    # Through the absence matcher, so it settles at once instead of waiting out a timeout.
    expect(other.input_blurred?).to eq(true)
    opened.close

    default_select.select_value("published")
    expect(default_select).to have_selected_value("published")
    expect(default_select).to have_selected_name("Published")
    expect(default_select.value).to eq("published")

    default_select.select_name("Archived")
    expect(default_select).to have_selected_value("archived")
    expect(default_select).to have_no_selected_name("Published")

    # Option checks open the panel when it is closed.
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

    # Selecting in one select while another one's panel is open leaves the other alone.
    multi.search("voy")
    default_select.select_value("scheduled")
    expect(default_select).to have_selected_value("scheduled")
    expect(multi).to have_selected_value("305")

    static =
      PageObjects::Components::UiKit::DSelect.at("[data-identifier='sg-static'][data-trigger]")
    expect(static).to have_option_value("mentions")
    static.close
    expect(static.trigger).to match_css("[aria-expanded='false']")
    static.close
    static.select_value("mentions")
    expect(static).to have_selected_value("mentions")
  end

  it "rejects an identifier that could break out of a selector" do
    expect {
      PageObjects::Components::UiKit::DSelect.by_identifier("sg-x'] , [data-content")
    }.to raise_error(ArgumentError, /unsafe DSelect identifier/)
  end

  it "works when built before the page renders, including on an inner input" do
    late = select_at("sg-default")
    inner =
      PageObjects::Components::UiKit::DSelect.at(
        "[data-identifier='sg-default'][data-trigger] .d-select__input",
      )

    visit "/styleguide/molecules/select?group=start"
    late.select_value("draft")
    expect(late).to have_selected_value("draft")
    inner.select_value("published")
    expect(inner).to have_selected_value("published")

    visit "/styleguide/molecules/select?group=start"
    inner.select_value("archived")
    expect(inner).to have_selected_value("archived")
  end

  it "works on mobile", mobile: true do
    visit "/styleguide/molecules/select?group=start"
    default_select = select_at("sg-default")

    default_select.search("arch")
    default_select.select_value("archived")

    expect(default_select).to have_selected_value("archived")
  end

  it "clears, searches through a panel filter, and sees options disabled at the cap" do
    visit "/styleguide/molecules/select?group=selection"
    clearable = select_at("sg-clearable")
    expect(clearable).to have_selected_value("303")
    clearable.clear
    expect(clearable).to have_selected_value("")

    toggle = select_at("sg-toggle")
    toggle.search("Matter")
    expect(toggle).to have_option_value("matterhorn")
    expect(toggle).to have_no_option_value("zugspitze")
    # A second search replaces the first.
    toggle.search("Zugspitze")
    expect(toggle).to have_option_value("zugspitze")
    expect(toggle).to have_no_option_value("matterhorn")
    toggle.close
    expect(toggle.trigger).to match_css("[aria-expanded='false']")

    # Opened through its input: the trigger's middle can be a chip's remove button.
    maximum = select_at("sg-maximum")
    maximum.open
    expect(maximum).to have_disabled_option("12")
  end

  it "finds rows that are not mounted, and collects every window in order" do
    visit "/styleguide/molecules/select?group=limits"
    large = select_at("sg-large-list")

    large.select_value(60)
    expect(large).to have_selected_value("60")

    expect(large).to have_option_value(60)
    expect(large.option_values).to eq((1..5000).map(&:to_s))
    expect(large).to have_option_value(30)
    large.select_value(75)
    expect(large).to have_selected_value(75)
  end

  it "reads and sets DSelect fields through the form page object" do
    visit "/styleguide/molecules/select?group=data"
    form = PageObjects::Components::FormKit.new("[data-test-select-form] .form-kit")

    expect(form.field("mountain")).to have_value("aconcagua")
    form.field("mountain").select("etna")
    expect(form.field("mountain")).to have_value("etna")

    expect(form.field("mountains")).to have_value("mont-blanc")
    form.field("mountains").select("Zugspitze")
    expect(form.field("mountains")).to have_value("mont-blanc,zugspitze")
  end

  context "with edge cases" do
    it "compares punctuated hooks literally when selecting and removing" do
      visit "/styleguide/molecules/select?group=start"
      select =
        PageObjects::Components::UiKit::DSelect.at("[data-identifier='sg-multi'][data-trigger]")
      literal = "both'\"quotes\\and[brackets],"

      expect(select).to have_option_value("302")
      page.execute_script(
        "arguments[0].setAttribute('data-value', arguments[1]); arguments[0].setAttribute('data-name', arguments[1]);",
        select.options.find { |option| option["data-value"] == "302" },
        literal,
      )
      expect(select).to have_option_value(literal)
      expect(select).to have_option_name(literal)
      select.select_name(literal)
      expect(select).to have_selected_value("302")

      page.execute_script(
        "arguments[0].setAttribute('data-value', arguments[1]);",
        select.chips.first,
        literal,
      )
      select.remove(literal)
      expect(select).to have_selected_value("")

      expect(select).to have_option_value("305")
      page.execute_script(
        "arguments[0].setAttribute('data-value', arguments[1]);",
        select.options.find { |option| option["data-value"] == "305" },
        literal,
      )
      select.select_value(literal)
      expect(select).to have_selected_value("305")
    end

    it "waits for selected hooks and options to lose their previous values" do
      visit "/styleguide/molecules/select?group=start"
      select =
        PageObjects::Components::UiKit::DSelect.at("[data-identifier='sg-default'][data-trigger]")
      select.select_value("published")
      expect(select).to have_selected_value("published")

      %w[value name]
        .zip(%w[published Published])
        .each do |hook, previous|
          page.execute_script(
            "setTimeout(() => arguments[0].setAttribute(arguments[1], ''), 500);",
            select.trigger,
            "data-#{hook}",
          )
          expect(select.public_send("has_no_selected_#{hook}?", previous)).to eq(true)
        end

      expect(select).to have_option_value("draft")
      %w[value name]
        .zip(%w[draft Draft])
        .each do |hook, previous|
          page.execute_script(
            "setTimeout(() => arguments[0].setAttribute(arguments[1], ''), 500);",
            select.options.find { |option| option["data-name"] == "Draft" },
            "data-#{hook}",
          )
          expect(select.public_send("has_no_option_#{hook}?", previous)).to eq(true)
        end
    end
  end
end
