# frozen_string_literal: true

require_relative "../../db/post_migrate/20261213022230_reconcile_assignment_tracking_post_visibility"

RSpec.describe ReconcileAssignmentTrackingPostVisibility do
  fab!(:admin)
  fab!(:topic, :topic_with_op)
  fab!(:target) { Fabricate(:post, topic: topic, user: admin) }

  def create_tracking_post(target, post_type: Post.types[:small_action], topic: nil)
    topic ||= self.topic
    Fabricate(
      :post,
      topic: topic,
      user: admin,
      post_type: post_type,
      action_code: "assigned_to_post",
    ).tap do |post|
      post.custom_fields["action_code_post_id"] = target.id.to_s
      post.custom_fields["action_code_path"] = "/p/#{target.id}"
      post.custom_fields["action_code_who"] = "someuser"
      post.save_custom_fields
    end
  end

  def run_migration
    migration = described_class.new
    migration.suppress_messages { migration.up }
  end

  def expect_redacted(tracking_post)
    redacted = Post.with_deleted.find(tracking_post.id)
    expect(redacted.deleted_at).to be_present
    expect(redacted.raw).to be_empty
    expect(redacted.cooked).to be_empty
    expect(redacted.action_code).to be_nil
    expect(redacted.custom_fields.keys).not_to include(
      "action_code_post_id",
      "action_code_path",
      "action_code_who",
    )
  end

  it "downgrades tracking posts whose target became a whisper" do
    target.update_columns(post_type: Post.types[:whisper])
    tracking_post = create_tracking_post(target)
    trashed_post = create_tracking_post(target).tap { |post| post.trash!(admin) }

    run_migration

    expect(tracking_post.reload.post_type).to eq(Post.types[:whisper])
    expect(tracking_post.deleted_at).to be_nil
    expect(tracking_post.custom_fields["action_code_path"]).to eq("/p/#{target.id}")
    expect(trashed_post.reload.post_type).to eq(Post.types[:whisper])
    expect(trashed_post.deleted_at).to be_present
  end

  it "redacts tracking posts for targets the audience can no longer see" do
    hidden_target = Fabricate(:post, topic: topic, user: admin, hidden: true)
    deleted_target = Fabricate(:post, topic: topic, user: admin)
    deleted_target.trash!(admin)
    other_topic = Fabricate(:topic_with_op)
    moved_target = Fabricate(:post, topic: topic, user: admin)
    moved_target.update_columns(topic_id: other_topic.id, post_number: 2, sort_order: 2)

    redacted_posts = [
      create_tracking_post(hidden_target),
      create_tracking_post(hidden_target, post_type: Post.types[:whisper]),
      create_tracking_post(deleted_target, post_type: Post.types[:whisper]),
      create_tracking_post(deleted_target, post_type: Post.types[:whisper]).tap do |post|
        post.trash!(admin)
      end,
      create_tracking_post(moved_target),
      create_tracking_post(moved_target, post_type: Post.types[:whisper]).tap do |post|
        post.trash!(admin)
      end,
    ]
    visible_tracking = create_tracking_post(target)

    run_migration

    redacted_posts.each { |tracking_post| expect_redacted(tracking_post) }
    expect(visible_tracking.reload.deleted_at).to be_nil
    expect(visible_tracking.custom_fields["action_code_post_id"]).to eq(target.id.to_s)
    expect(visible_tracking.custom_fields["action_code_path"]).to eq("/p/#{target.id}")
  end

  it "is idempotent" do
    target.update_columns(post_type: Post.types[:whisper])
    tracking_post = create_tracking_post(target)

    run_migration
    run_migration

    expect(tracking_post.reload.post_type).to eq(Post.types[:whisper])
    expect(tracking_post.deleted_at).to be_nil
  end
end
