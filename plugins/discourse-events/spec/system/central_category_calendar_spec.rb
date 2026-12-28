# frozen_string_literal: true

describe "Central category calendar", time: Time.utc(2026, 12, 28, 12) do
  fab!(:admin)

  let(:calendar_user) { admin }

  let(:category_page) { PageObjects::Pages::Category.new }
  let(:topic_list) { PageObjects::Components::TopicList.new }
  let(:calendar_selector) { "#category-events-calendar .fc" }
  let(:event_selector) { "#{calendar_selector} .fc-event-title" }

  def create_event(category, title, day)
    topic = Fabricate(:topic, category:, title:, user: admin)
    post = Fabricate(:post, topic:, user: admin)

    Fabricate(
      :event,
      post:,
      status: DiscourseEvents::Events::Event.statuses[:standalone],
      original_starts_at: Time.utc(2026, 12, day, 10),
    )

    topic
  end

  before do
    SiteSetting.max_category_nesting = 3
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true

    @root = Fabricate(:category, default_list_filter: "none")
    @child = Fabricate(:category, parent_category: @root)
    @grandchild = Fabricate(:category, parent_category: @child)
    @unrelated = Fabricate(:category)

    @root_topic = create_event(@root, "Central planning meeting", 29)
    @child_topic = create_event(@child, "Engineering team workshop", 30)
    @grandchild_topic = create_event(@grandchild, "Specialist research seminar", 31)
    @unrelated_topic = create_event(@unrelated, "Independent community gathering", 30)

    SiteSetting.events_calendar_categories = @root.id.to_s
    SiteSetting.calendar_categories =
      "categoryId=#{@root.id};weekends=true;defaultView=month"

    sign_in(calendar_user)
  end

  it "preserves existing topic-list filtering by default" do
    category_page.visit(@root)

    expect(page).to have_css(event_selector, text: @root_topic.title)
    expect(page).to have_no_css(event_selector, text: @child_topic.title)
    expect(page).to have_no_css(event_selector, text: @grandchild_topic.title)

    expect(topic_list).to have_topic(@root_topic)
    expect(topic_list).to have_no_topic(@child_topic)
    expect(topic_list).to have_no_topic(@grandchild_topic)
  end

  it "preserves inherited calendars by default" do
    category_page.visit(@child)

    expect(page).to have_css(event_selector, text: @child_topic.title)
    expect(page).to have_css(event_selector, text: @grandchild_topic.title)
    expect(page).to have_no_css(event_selector, text: @root_topic.title)
  end

  context "with central calendar mode enabled" do
    before do
      SiteSetting.calendar_categories += ";centralCalendar=true"
    end

    it "includes descendant events independently of the topic list" do
      category_page.visit(@root)

      expect(page).to have_css(event_selector, text: @root_topic.title)
      expect(page).to have_css(event_selector, text: @child_topic.title)
      expect(page).to have_css(event_selector, text: @grandchild_topic.title)
      expect(page).to have_no_css(event_selector, text: @unrelated_topic.title)

      expect(topic_list).to have_topic(@root_topic)
      expect(topic_list).to have_no_topic(@child_topic)
      expect(topic_list).to have_no_topic(@grandchild_topic)
    end

    it "does not display inherited calendars in descendants" do
      category_page.visit(@child)

      expect(topic_list).to have_topic(@child_topic)
      expect(page).to have_no_css(calendar_selector)

      category_page.visit(@grandchild)

      expect(topic_list).to have_topic(@grandchild_topic)
      expect(page).to have_no_css(calendar_selector)
    end

    context "when viewing as a regular user" do
      let(:calendar_user) { Fabricate(:user) }

      it "excludes events from restricted descendant categories" do
        restricted_category =
          Fabricate(:private_category, parent_category: @child, group: Fabricate(:group))

        restricted_topic =
          create_event(restricted_category, "Restricted planning meeting", 30)

        category_page.visit(@root)

        expect(page).to have_css(event_selector, text: @root_topic.title)
        expect(page).to have_css(event_selector, text: @child_topic.title)
        expect(page).to have_css(event_selector, text: @grandchild_topic.title)
        expect(page).to have_no_css(event_selector, text: restricted_topic.title)
      end
    end

    it "preserves explicitly configured descendant calendars" do
      SiteSetting.events_calendar_categories =
        "#{@root.id}|#{@child.id}"

      category_page.visit(@child)

      expect(page).to have_css(event_selector, text: @child_topic.title)
      expect(page).to have_css(event_selector, text: @grandchild_topic.title)
      expect(page).to have_no_css(event_selector, text: @root_topic.title)
    end
  end
end
