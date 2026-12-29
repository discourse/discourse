# frozen_string_literal: true

RSpec.describe PostVoting::CommentCreator do
  fab!(:topic) { Fabricate(:topic, subtype: Topic::POST_VOTING_SUBTYPE) }
  fab!(:post) { Fabricate(:post, topic:) }
  fab!(:user)

  before { SiteSetting.post_voting_enabled = true }

  it "locks the parent post row before counting comments" do
    queries =
      track_sql_queries do
        described_class.create(user:, post_id: post.id, raw: "hello world comment")
      end

    lock_index =
      queries.index do |sql|
        sql.match?(/SELECT .* FROM "posts" WHERE .* "posts"\."id" = #{post.id} .*FOR UPDATE/)
      end
    count_index =
      queries.index { |sql| sql.match?(/SELECT COUNT\(\*\) FROM "post_voting_comments"/) }

    expect(lock_index).not_to be_nil
    expect(count_index).not_to be_nil
    expect(lock_index).to be < count_index
  end

  it "returns a limit error when the per-post comment limit is reached" do
    SiteSetting.post_voting_comment_limit_per_post = 1

    first_comment = described_class.create(user:, post_id: post.id, raw: "first comment body")
    expect(first_comment).to be_persisted

    second_comment = described_class.create(user:, post_id: post.id, raw: "second comment body")
    expect(second_comment).not_to be_persisted
    expect(second_comment.errors[:base]).to eq(
      [I18n.t("post_voting.comment.errors.limit_exceeded", limit: 1)],
    )
    expect(PostVotingComment.where(post_id: post.id).count).to eq(1)
  end
end
