# frozen_string_literal: true

RSpec.describe TopicViewSerializer do
  fab!(:review_group, :group)
  fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }
  fab!(:first_post, :post)
  fab!(:suggestion) { Fabricate(:suggested_edit, post: first_post) }

  before do
    SiteSetting.suggested_edits_enabled = true
    SiteSetting.suggested_edits_review_groups = review_group.id.to_s
  end

  def serialize(user)
    topic_view = TopicView.new(first_post.topic_id, user)
    described_class.new(topic_view, scope: topic_view.guardian, root: false).as_json
  end

  it "sends reviewers the pending count and suggesters their own pending suggestion" do
    reviewer_json = nil
    queries = track_sql_queries { reviewer_json = serialize(reviewer) }

    expect(reviewer_json).to include(
      pending_suggested_edit_count: 1,
      own_pending_suggested_edit_id: nil,
    )
    expect(queries.grep(/FROM "suggested_edits"/).size).to eq(2)
    expect(serialize(first_post.user)[:pending_suggested_edit_count]).to eq(1)

    suggester_json = serialize(suggestion.user)
    expect(suggester_json[:own_pending_suggested_edit_id]).to eq(suggestion.id)
    expect(suggester_json).not_to have_key(:pending_suggested_edit_count)

    suggestion.stale!
    expect(serialize(suggestion.user)[:own_pending_suggested_edit_id]).to be_nil
  end

  it "looks up nothing for anonymous users" do
    queries = track_sql_queries { serialize(nil) }
    expect(queries.grep(/FROM "suggested_edits"/)).to be_empty
  end

  it "takes the position to follow live updates from before it reads the counts" do
    channel = DiscourseSuggestedEdits::Publisher.channel(first_post.topic)
    allow(MessageBus).to receive(:last_id).and_call_original
    allow(MessageBus).to receive(:last_id).with(channel).and_wrap_original do |original, *args|
      original.call(*args).tap { suggestion.withdrawn! }
    end

    expect(serialize(reviewer)).to include(
      suggested_edits_message_bus_last_id: MessageBus.backend_instance.last_id(channel),
      pending_suggested_edit_count: 0,
    )
  end

  it "sends nothing while the plugin is disabled" do
    SiteSetting.suggested_edits_enabled = false

    expect(serialize(reviewer).keys.grep(/suggested_edit/)).to be_empty
  end

  it "copes with a deleted first post" do
    first_post.trash!

    expect(serialize(Fabricate(:admin)).keys).not_to include(
      :pending_suggested_edit_count,
      :own_pending_suggested_edit_id,
    )
  end
end
