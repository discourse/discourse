# frozen_string_literal: true

RSpec.describe "Filtering events by start date" do
  let(:filter) { PageObjects::Components::TopicQueryFilter.new }
  let(:calendar) do
    PageObjects::Components::PikadayCalendar.new(".filter-navigation-token__calendar")
  end

  before do
    SiteSetting.enable_topic_filter_builder = true
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
  end

  it "shows both date boundaries and lets you change a future date in the calendar" do
    year = Date.current.year + 1
    query = "event-after:#{year}-01-10 event-before:#{year}-02-01"
    visit("/filter?#{URI.encode_www_form(q: query)}")

    after_label = "Events starting on or after Jan 10, #{year}"
    expect(filter).to have_token("event-after", text: after_label)
    expect(filter).to have_token("event-before", text: "Events starting before Feb 1, #{year}")

    find(".filter-navigation-token__value", text: after_label).click
    expect(calendar.visible_pikaday).to have_css("td.is-selected", text: "10")
    calendar.select_day(15)
    expect(filter).to have_query("event-after:#{year}-01-15 event-before:#{year}-02-01")

    page.refresh
    expect(filter).to have_token("event-after", text: "Events starting on or after Jan 15, #{year}")
  end
end
