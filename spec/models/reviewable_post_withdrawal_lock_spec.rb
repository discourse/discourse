# frozen_string_literal: true

RSpec.describe ReviewablePost do
  self.use_transactional_tests = false

  let!(:admin) { Fabricate(:admin) }
  let!(:author) { Fabricate(:user) }
  let!(:withdrawal_group) { Fabricate(:group) }
  let(:first_post) { create_post(user: admin) }
  let(:reply) { create_post(topic: first_post.topic, user: author) }

  let(:reviewable) { described_class.queue_for_review(reply) }

  before do
    withdrawal_group.add(author)
    SiteSetting.immediately_delete_own_posts_and_topics_allowed_groups = withdrawal_group.id.to_s
    SiteSetting.delete_removed_posts_after = 24
    # Create the reply only after group membership has been established.
    reply.reload
    SiteSetting.review_every_post = true

    expect(Guardian.new(author.reload).in_own_content_deletion_group?).to eq(true)
    expect(reviewable).to be_pending
    UserSilencer.silence(author, admin, post_id: reply.id)

    PostDestroyer.new(author, reply.reload).destroy

    expect(reply.reload).to be_trashed
    expect(reviewable.reload).to be_pending
  end

  after do
    reviewable&.destroy!

    PostDestroyer.new(admin, first_post.reload, force_destroy: true).destroy

    withdrawal_group.destroy!
    author.destroy!
    admin.destroy!
  end

  it "holds the post row lock while checking author recovery permission" do
    pool = Post.connection_pool
    observer = pool.checkout(2)
    probe = "SELECT id FROM posts WHERE id = #{reply.id} FOR UPDATE NOWAIT"

    expect(observer.select_value("SELECT id FROM posts WHERE id = #{reply.id}")).to eq(reply.id)
    expect { observer.execute(probe) }.not_to raise_error

    destroyer = PostDestroyer.new(author, reply.reload)
    guardian = destroyer.send(:guardian)

    allow(guardian).to receive(
      :can_recover_own_soft_deleted_post?,
    ).and_wrap_original do |original, post|
      expect { observer.execute(probe) }.to raise_error(ActiveRecord::LockWaitTimeout)
      original.call(post)
    end

    destroyer.recover

    expect(guardian).to have_received(:can_recover_own_soft_deleted_post?).with(reply)
    expect(reply.reload).not_to be_trashed
    expect { observer.execute(probe) }.not_to raise_error
  ensure
    pool.checkin(observer) if observer
  end

  it "locks the post before incrementing the reviewable version" do
    pool = Post.connection_pool
    observer = pool.checkout(2)
    probe = "SELECT id FROM posts WHERE id = #{reply.id} FOR UPDATE NOWAIT"

    expect(observer.select_value("SELECT id FROM posts WHERE id = #{reply.id}")).to eq(reply.id)
    expect { observer.execute(probe) }.not_to raise_error

    allow(reviewable).to receive(:increment_version!).and_wrap_original do |original, version|
      expect { observer.execute(probe) }.to raise_error(ActiveRecord::LockWaitTimeout)
      original.call(version)
    end

    expect(reviewable.perform(admin, :reject_and_keep_deleted)).to be_success

    expect(reviewable).to have_received(:increment_version!).with(nil)
    expect(reply.reload).to be_trashed
    expect(reply.custom_fields[PostDestroyer::AUTHOR_RECOVERY_REVOKED]).to be_truthy
    expect { observer.execute(probe) }.not_to raise_error
  ensure
    pool.checkin(observer) if observer
  end
end
