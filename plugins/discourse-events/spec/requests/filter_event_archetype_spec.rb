# frozen_string_literal: true

RSpec.describe "Event filtering across topic archetypes" do
  fab!(:admin)
  fab!(:member) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:outsider) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:category)

  fab!(:group) do
    Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]).tap { |g| g.add(member) }
  end

  def create_event_post(starts_at:, **options)
    ends_at = starts_at + 1.hour

    raw = <<~RAW
      [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC"]
      Topic archetype event filtering regression.
      [/event]
    RAW

    create_post(raw:, **options)
  end

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:trust_level_0].to_s

    @regular_event =
      create_event_post(user: admin, category: category.id, starts_at: 3.days.from_now)

    @direct_pm_event =
      create_event_post(
        user: admin,
        archetype: Archetype.private_message,
        target_usernames: [member.username],
        starts_at: 1.day.from_now,
      )

    @group_pm_event =
      create_event_post(
        user: admin,
        archetype: Archetype.private_message,
        target_group_names: [group.name],
        starts_at: 2.days.from_now,
      )

    @unrelated_pm_event =
      create_event_post(
        user: admin,
        archetype: Archetype.private_message,
        target_usernames: [outsider.username],
        starts_at: 4.days.from_now,
      )

    @plain_pm =
      create_post(
        user: admin,
        archetype: Archetype.private_message,
        target_usernames: [member.username],
      )

    expect(
      [@regular_event, @direct_pm_event, @group_pm_event, @unrelated_pm_event].map do |post|
        post.reload.event
      end,
    ).to all(be_present)
  end

  def filtered_ids(query)
    get "/filter.json", params: { q: query }

    expect(response).to have_http_status(:ok)

    response.parsed_body.fetch("topic_list").fetch("topics").map { |topic| topic.fetch("id") }
  end

  it "keeps the existing default event-filtering behaviour" do
    sign_in(member)

    expect(filtered_ids("event:any")).to contain_exactly(@regular_event.topic_id)
  end

  it "combines accessible events and orders them chronologically" do
    sign_in(member)

    expect(filtered_ids("event:any archetype:regular,private_message order:event-start-asc")).to eq(
      [@direct_pm_event.topic_id, @group_pm_event.topic_id, @regular_event.topic_id],
    )
  end

  it "selects only private messages containing events" do
    sign_in(member)

    expect(filtered_ids("event:any archetype:private_message")).to contain_exactly(
      @direct_pm_event.topic_id,
      @group_pm_event.topic_id,
    )
  end

  it "does not expose inaccessible events or include non-event messages" do
    sign_in(outsider)

    expect(filtered_ids("event:any archetype:regular,private_message")).to contain_exactly(
      @regular_event.topic_id,
      @unrelated_pm_event.topic_id,
    )
  end

  it "does not expose private-message events to anonymous users" do
    expect(filtered_ids("event:any archetype:regular,private_message")).to contain_exactly(
      @regular_event.topic_id,
    )
  end
end
