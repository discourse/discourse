# frozen_string_literal: true

# Real-browser coverage for the styleguide's two paged sources, which differ in how they describe
# what remains (a total against bare more-ness) and so drive separate engine paths. Both are
# deliberately slow (900ms), which a real browser keeps and QUnit does not: there the debounce
# drops to 10ms and every `await` drains the runloop, so two loads can never overlap.
#
# Never count rows of a long result: the listbox is windowed by `DVirtualList`, so counting
# mounted `[role='option']` elements measures the window. Only rows near the top of a result set
# are named, since rows below the window are not mounted.
describe "UiKit | DSelect paged sources" do
  fab!(:admin)

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
    visit "/styleguide/molecules/select?group=data"
  end

  # Fetching another page for the SAME query appends rows; it must never move the viewport. The
  # scroll reset belongs to a new query, and a reveal is triggered by scrolling to the bottom.
  def expect_viewport_kept_while_revealing(combobox)
    combobox.scroll_listbox_to_bottom
    expect(combobox.list_scroll_top).to be > 0

    # Sampled across the whole fetch rather than checked once at the end: the reset lands the
    # moment the page is appended, and a single late read could miss it.
    offsets = []
    20.times do
      sleep 0.15
      offsets << combobox.list_scroll_top
    end

    expect(offsets).to all(be > 0),
    "the viewport jumped to the top while revealing: #{offsets.inspect}"
  end

  # Topic titles end in "#<id>" over 1..5000 and the prose carries no digits, so a numeric query
  # is a substring match on the id and each shortening widens the set. The regexes are
  # end-anchored because "#12" is also a prefix of "#1234". Each step names a row the previous
  # query could not match, which lands at index 0 or 1 of the widened set, inside the window.
  REFILTER_STEPS = [
    ["123", /#1123$/], # 1123 contains "123" but not "1234"; index 1
    ["12", /#12$/], # 12 contains "12" but not "123";      index 0
    ["1", /#1$/], # 1 contains "1" but not "12";         index 0
  ]

  it "keeps the viewport while a paged source reveals, and re-queries on every backspace" do
    combobox = PageObjects::Components::UiKit::DSelect.by_identifier("sg-paged")
    combobox.open
    expect(page).to have_css(combobox.option_selector, wait: 20)
    expect_viewport_kept_while_revealing(combobox)

    # Deleting a character must re-query, and the rows must belong to the query in the input.
    combobox.input.send_keys("1234")
    # The count pins the settled long query: every wider, earlier result set has more rows.
    expect(page).to have_css(combobox.option_selector, text: /#1234$/, count: 1, wait: 20)

    REFILTER_STEPS.each do |value, newly_matching|
      combobox.input.send_keys(:backspace)
      expect(combobox.input.value).to eq(value)
      expect(page).to have_css(combobox.option_selector, text: newly_matching, wait: 20)
    end
  end

  it "sizes a cursor source by its loaded rows while paging, and by the real count once complete" do
    combobox = PageObjects::Components::UiKit::DSelect.by_identifier("sg-paged-cursor")
    combobox.open

    # A cursor source still paging is sized by what it has loaded, never by the -1 sentinel,
    # which assistive tech renders unusably. One page of 50 has landed.
    expect(page).to have_css(combobox.option_selector, wait: 10)
    expect(combobox.options.first[:"aria-setsize"]).to eq("50")

    expect_viewport_kept_while_revealing(combobox)

    # Narrow enough that the source exhausts within a single page and declares completeness.
    combobox.input.send_keys("#4242")
    expect(page).to have_css(combobox.option_selector, count: 1, wait: 10)
    expect(combobox.options.first[:"aria-setsize"]).to eq("1")
  end
end
