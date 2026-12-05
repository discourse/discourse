# frozen_string_literal: true

describe "Detect human activity" do
  fab!(:topic) { Fabricate(:post).topic }
  let(:discovery) { PageObjects::Pages::Discovery.new }

  def flush_engagement
    page.driver.with_playwright_page do |pw_page|
      pw_page.evaluate("window.dispatchEvent(new Event('pagehide'))")
    end
  end

  def engagement
    BrowserPageviewSessionEngagement.first
  end

  it "stores continuous mouse movement and time to first interaction" do
    visit("/")
    expect(discovery.topic_list).to have_topics(count: 1)

    # `steps` interpolates the movement into many small mousemove events,
    # mimicking the continuous path a real pointer traces.
    page.driver.with_playwright_page { |pw_page| pw_page.mouse.move(400, 400, steps: 30) }
    page.driver.with_playwright_page { |pw_page| pw_page.keyboard.press("a") }
    flush_engagement

    try_until_success { expect(BrowserPageviewSessionEngagement.count).to eq(1) }
    expect(engagement.mouse_move_events).to be > 0
    expect(engagement.time_to_first_interaction_ms).to be_present
  end

  it "ignores teleporting mouse jumps" do
    visit("/")
    expect(discovery.topic_list).to have_topics(count: 1)

    # Each move jumps straight to its destination with no intermediate events,
    # the way a script driving the cursor would. A real keypress and click meet
    # the two-category threshold so a snapshot is sent.
    page.driver.with_playwright_page do |pw_page|
      pw_page.mouse.move(50, 50)
      pw_page.mouse.move(600, 600)
      pw_page.mouse.move(50, 600)
      pw_page.keyboard.press("a")
      pw_page.mouse.down
      pw_page.mouse.up
    end
    flush_engagement

    try_until_success { expect(BrowserPageviewSessionEngagement.count).to eq(1) }
    expect(engagement.mouse_move_events).to eq(0)
    expect(engagement.key_events).to eq(1)
  end

  it "accumulates engaged duration while the tab is visible and focused" do
    page.driver.with_playwright_page { |pw_page| pw_page.clock.install }
    visit("/")
    expect(discovery.topic_list).to have_topics(count: 1)

    # Advance the browser's monotonic clock while the tab is visible and focused.
    page.driver.with_playwright_page do |pw_page|
      pw_page.keyboard.press("a")
      pw_page.mouse.down
      pw_page.mouse.up
      pw_page.clock.fast_forward(1200)
    end
    flush_engagement

    try_until_success { expect(BrowserPageviewSessionEngagement.count).to eq(1) }
    expect(engagement.engaged_seconds).to be >= 1
  end

  it "counts back/forward navigation" do
    visit("/")
    expect(discovery.topic_list).to have_topics(count: 1)

    # In-app navigation uses pushState (no popstate); the back button does fire
    # popstate, which is what we count.
    discovery.topic_list.visit_topic(topic)
    page.go_back
    page.driver.with_playwright_page { |pw_page| pw_page.keyboard.press("a") }
    flush_engagement

    try_until_success { expect(BrowserPageviewSessionEngagement.count).to eq(1) }
    expect(engagement.back_forward_events).to eq(1)
  end
end
