# frozen_string_literal: true

RSpec.describe "Topic filter archetypes" do
  fab!(:admin)
  fab!(:other_admin, :admin)
  fab!(:member) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:outsider) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:regular_topic, :topic)

  fab!(:group) do
    Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]).tap { |g| g.add(member) }
  end

  fab!(:direct_pm) do
    create_post(
      user: admin,
      target_usernames: [member.username],
      archetype: Archetype.private_message,
    ).topic
  end

  fab!(:group_pm) do
    create_post(
      user: admin,
      target_group_names: [group.name],
      archetype: Archetype.private_message,
    ).topic
  end

  fab!(:unrelated_pm) do
    create_post(
      user: admin,
      target_usernames: [outsider.username],
      archetype: Archetype.private_message,
    ).topic
  end

  def filtered_ids(query, **params)
    get "/filter.json", params: { q: query, **params }
    expect(response).to have_http_status(:ok)

    ids = response.parsed_body.fetch("topic_list").fetch("topics").map { |topic| topic.fetch("id") }

    ids & [regular_topic.id, direct_pm.id, group_pm.id, unrelated_pm.id]
  end

  it "preserves the existing default regular-topic scope" do
    sign_in(member)

    expect(filtered_ids("")).to contain_exactly(regular_topic.id)
  end

  it "supports explicitly selecting regular topics" do
    sign_in(member)

    expect(filtered_ids("archetype:regular")).to contain_exactly(regular_topic.id)
  end

  it "includes accessible direct and group PMs in a combined scope" do
    sign_in(member)

    expect(filtered_ids("archetype:regular,private_message")).to contain_exactly(
      regular_topic.id,
      direct_pm.id,
      group_pm.id,
    )
  end

  it "supports selecting only accessible private messages" do
    sign_in(member)

    expect(filtered_ids("archetype:private_message")).to contain_exactly(direct_pm.id, group_pm.id)
  end

  it "does not expose PMs to unrelated users" do
    sign_in(outsider)

    expect(filtered_ids("archetype:regular,private_message")).to contain_exactly(
      regular_topic.id,
      unrelated_pm.id,
    )
  end

  it "does not discover unrelated PMs solely through admin privileges" do
    sign_in(other_admin)

    expect(filtered_ids("archetype:regular,private_message")).to contain_exactly(regular_topic.id)
  end

  it "only includes regular topics for anonymous users in a combined scope" do
    expect(filtered_ids("archetype:regular,private_message")).to contain_exactly(regular_topic.id)
  end

  it "returns no private messages for anonymous users" do
    expect(filtered_ids("archetype:private_message")).to be_empty
  end

  it "paginates a combined scope across topic archetypes" do
    sign_in(member)

    regular_topic.update_columns(created_at: 3.days.ago)
    direct_pm.update_columns(created_at: 2.days.ago)
    group_pm.update_columns(created_at: 1.day.ago)

    query = "archetype:regular,private_message order:created-asc"

    stub_const(TopicQuery, :DEFAULT_PER_PAGE_COUNT, 1) do
      expect(filtered_ids(query, page: 0)).to eq([regular_topic.id])
      expect(filtered_ids(query, page: 1)).to eq([direct_pm.id])
      expect(filtered_ids(query, page: 2)).to eq([group_pm.id])
      expect(filtered_ids(query, page: 3)).to be_empty
    end
  end

  it "includes accessible PMs in unified New tracking metadata" do
    SiteSetting.enable_unified_new = true
    sign_in(member)

    query = "archetype:regular,private_message"

    expect(filtered_ids(query, subset: "new")).to contain_exactly(
      regular_topic.id,
      direct_pm.id,
      group_pm.id,
    )

    expect(response.parsed_body["topic_list"]["filter_new_topic_ids"]).to contain_exactly(
      regular_topic.id,
      direct_pm.id,
      group_pm.id,
    )
  end

  it "respects notification states across the combined scope" do
    sign_in(member)

    TopicUser.change(
      member.id,
      direct_pm.id,
      notification_level: TopicUser.notification_levels[:muted],
    )

    query = "archetype:regular,private_message"

    expect(filtered_ids(query)).to contain_exactly(regular_topic.id, group_pm.id)

    expect(filtered_ids("#{query} in:muted")).to contain_exactly(direct_pm.id)
  end

  it "combines archetype selection with status filters" do
    sign_in(member)

    direct_pm.update!(closed: true)

    expect(filtered_ids("archetype:regular,private_message status:closed")).to contain_exactly(
      direct_pm.id,
    )
  end

  it "does not allow explicit topic selection to bypass PM permissions" do
    sign_in(member)

    expect(filtered_ids("archetype:private_message topic:#{unrelated_pm.id}")).to be_empty
  end

  it "does not expand PM discovery for an unknown archetype" do
    sign_in(member)

    expect(filtered_ids("archetype:unknown")).to contain_exactly(regular_topic.id)
  end

  it "does not expand PM discovery through negation alone" do
    sign_in(member)

    expect(filtered_ids("-archetype:regular")).to be_empty
  end

  it "supports excluding an archetype from an explicit combined scope" do
    sign_in(member)

    expect(
      filtered_ids("archetype:regular,private_message -archetype:private_message"),
    ).to contain_exactly(regular_topic.id)
  end

  it "does not opt into PM discovery through quoted search text" do
    sign_in(member)

    ids = filtered_ids('"literal archetype:private_message text"')

    expect(ids & [direct_pm.id, group_pm.id]).to be_empty
  end
end
