# frozen_string_literal: true

RSpec.describe TopicListItemSerializer do
  fab!(:review_group, :group)
  fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }
  fab!(:suggestion, :suggested_edit)
  fab!(:other_post, :post)

  before do
    SiteSetting.suggested_edits_enabled = true
    SiteSetting.suggested_edits_review_groups = review_group.id.to_s
  end

  def counts_for(user)
    TopicQuery
      .new(user)
      .list_latest
      .topics
      .to_h do |topic|
        [topic.id, described_class.new(topic, scope: user.guardian, root: false).as_json]
      end
      .transform_values { |json| json[:suggested_edit_count] }
  end

  it "sends pending counts to reviewers, loading them once for the whole list" do
    counts = nil
    queries = track_sql_queries { counts = counts_for(reviewer) }

    expect(counts).to eq(suggestion.post.topic_id => 1, other_post.topic_id => 0)
    expect(queries.grep(/FROM "suggested_edits"/).size).to eq(1)
  end

  it "does not send counts to other users, including the post author" do
    expect(counts_for(suggestion.post.user).values).to all(be_nil)
  end
end
