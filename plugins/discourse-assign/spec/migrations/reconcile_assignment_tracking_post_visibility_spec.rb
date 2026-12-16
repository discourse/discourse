# frozen_string_literal: true

require_relative "../../db/post_migrate/20261213022230_reconcile_assignment_tracking_post_visibility"

RSpec.describe ReconcileAssignmentTrackingPostVisibility do
  fab!(:admin)
  fab!(:topic, :topic_with_op)
  fab!(:target) { Fabricate(:post, topic: topic, user: admin) }

  def create_tracking_post(target, post_type: Post.types[:small_action])
    Fabricate(:post, topic: topic, user: admin, post_type: post_type).tap do |post|
      post.custom_fields["action_code_post_id"] = target.id.to_s
      post.save_custom_fields
    end
  end

  def run_migration
    migration = described_class.new
    migration.suppress_messages { migration.up }
  end

  it "downgrades public tracking posts whose target became a whisper" do
    target.update_columns(post_type: Post.types[:whisper])
    tracking_post = create_tracking_post(target)

    run_migration

    expect(tracking_post.reload.post_type).to eq(Post.types[:whisper])
    expect(tracking_post.deleted_at).to be_nil
  end

  it "trashes tracking posts whose target is hidden" do
    target.update_columns(hidden: true)
    small_action = create_tracking_post(target)
    whisper = create_tracking_post(target, post_type: Post.types[:whisper])

    run_migration

    expect(Post.with_deleted.find(small_action.id).deleted_at).to be_present
    expect(Post.with_deleted.find(whisper.id).deleted_at).to be_present
  end

  it "trashes tracking posts whose target is deleted" do
    tracking_post = create_tracking_post(target, post_type: Post.types[:whisper])
    target.trash!(admin)

    run_migration

    expect(Post.with_deleted.find(tracking_post.id).deleted_at).to be_present
  end

  it "trashes tracking posts whose target moved to a different topic" do
    other_topic = Fabricate(:topic_with_op)
    target.update_columns(topic_id: other_topic.id, post_number: 2, sort_order: 2)
    small_action = create_tracking_post(target)
    whisper = create_tracking_post(target, post_type: Post.types[:whisper])

    run_migration

    expect(Post.with_deleted.find(small_action.id).deleted_at).to be_present
    expect(Post.with_deleted.find(whisper.id).deleted_at).to be_present
  end

  it "leaves tracking posts for visible targets untouched" do
    tracking_post = create_tracking_post(target)

    run_migration

    expect(tracking_post.reload.post_type).to eq(Post.types[:small_action])
    expect(tracking_post.deleted_at).to be_nil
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
