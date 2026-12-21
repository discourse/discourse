# frozen_string_literal: true

RSpec.describe DiscourseEvents::Events::Parser do
  fab!(:admin)
  fab!(:member) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
  fab!(:public_category, :category)
  fab!(:restricted_group, :group)
  fab!(:restricted_category) do
    Fabricate(
      :private_category,
      group: restricted_group,
      name: "Board Strategy",
      slug: "board-strategy",
    )
  end

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_allowed_on_groups =
      "#{Group::AUTO_GROUPS[:trust_level_1]}|#{Group::AUTO_GROUPS[:staff]}"
  end

  it "keeps restricted category hashtags raw in parsed events on public topics" do
    post = create_post(user: admin, category: public_category, raw: <<~MD)
      [event start="2026-12-30 10:00"]
      Review ##{restricted_category.slug}
      [/event]
    MD

    events = DiscourseEvents::Events::Parser.extract_events(post)
    expect(events.first[:description]).not_to include(restricted_category.name)
    expect(events.first[:description]).to include("##{restricted_category.slug}")
  end

  it "resolves restricted category hashtags in parsed events inside that restricted category" do
    post = create_post(user: admin, category: restricted_category, raw: <<~MD)
      [event start="2026-12-30 10:00"]
      Review ##{restricted_category.slug}
      [/event]
    MD

    events = DiscourseEvents::Events::Parser.extract_events(post)
    expect(events.first[:description]).to include(restricted_category.name)
  end
end
