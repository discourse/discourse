# frozen_string_literal: true

describe "Detect human activity" do
  fab!(:topic) { Fabricate(:post).topic }
  let(:discovery) { PageObjects::Pages::Discovery.new }

  before do
    SiteSetting.dashboard_improvements = true
    SiteSetting.persist_browser_pageview_events = true
  end

  def flush_engagement
    page.driver.with_browser_page do |browser_page|
      browser_page.evaluate("window.dispatchEvent(new Event('pagehide'))")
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
    page.driver.with_browser_page { |browser_page| browser_page.mouse.move(400, 400, steps: 30) }
    page.driver.with_browser_page { |browser_page| browser_page.keyboard.press("a") }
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
    page.driver.with_browser_page do |browser_page|
      browser_page.mouse.move(50, 50)
      browser_page.mouse.move(600, 600)
      browser_page.mouse.move(50, 600)
      browser_page.keyboard.press("a")
      browser_page.mouse.down
      browser_page.mouse.up
    end
    flush_engagement

    try_until_success { expect(BrowserPageviewSessionEngagement.count).to eq(1) }
    expect(engagement.mouse_move_events).to eq(0)
    expect(engagement.key_events).to eq(1)
  end

  it "accumulates engaged duration while the tab is visible and focused" do
    visit("/")
    expect(discovery.topic_list).to have_topics(count: 1)

    page.driver.with_browser_page do |browser_page|
      browser_page.keyboard.press("a")
      browser_page.mouse.down
      browser_page.mouse.up
    end
    # Advance the browser's monotonic clock while the tab is visible and focused.
    page.execute_script(<<~JS)
      const now = performance.now.bind(performance);
      performance.now = () => now() + 1200;
    JS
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
    page.driver.with_browser_page { |browser_page| browser_page.keyboard.press("a") }
    flush_engagement

    try_until_success { expect(BrowserPageviewSessionEngagement.count).to eq(1) }
    expect(engagement.back_forward_events).to eq(1)
  end
end
