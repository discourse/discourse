# frozen_string_literal: true

RSpec.describe Draft do
  fab!(:user)
  fab!(:post)
  let(:topic_key_1) { Draft::NEW_TOPIC + "_0001" }
  let(:topic_key_2) { Draft::NEW_TOPIC + "_0002" }
  let(:pm_key_1) { Draft::NEW_PRIVATE_MESSAGE + "_0001" }
  let(:pm_key_2) { Draft::NEW_PRIVATE_MESSAGE + "_0002" }

  it { is_expected.to have_many(:upload_references).dependent(:delete_all) }

  describe ".allowed_draft_posts_for_user" do
    it "preloads the user's hidden posts but not another author's" do
      own_hidden = Fabricate(:post, topic: post.topic, user: user, hidden: true)
      other_hidden = Fabricate(:post, topic: post.topic, hidden: true)
      ids = [post.id, own_hidden.id, other_hidden.id]
      expect(Draft.allowed_draft_posts_for_user(user).where(id: ids)).to contain_exactly(
        post,
        own_hidden,
      )
    end
  end

  describe "system user" do
    it "can not set drafts" do
      # fake a sequence
      DraftSequence.create!(user_id: Discourse.system_user.id, draft_key: "abc", sequence: 10)

      seq = Draft.set(Discourse.system_user, "abc", 0, { reply: "hi" }.to_json)
      expect(seq).to eq(0)

      draft = Draft.get(Discourse.system_user, "abc", 0)
      expect(draft).to eq(nil)

      draft = Draft.get(Discourse.system_user, "abc", 1)
      expect(draft).to eq(nil)
    end
  end

  describe "backup_drafts_to_pm_length" do
    it "correctly backs up drafts to a personal message" do
      SiteSetting.backup_drafts_to_pm_length = 1

      draft = { reply: "this is a reply", random_key: "random" }

      seq = Draft.set(user, "xyz", 0, draft.to_json)
      draft["reply"] = "test" * 100

      half_grace = (SiteSetting.editing_grace_period / 2 + 1).seconds

      freeze_time half_grace.from_now
      seq = Draft.set(user, "xyz", seq, draft.to_json)

      draft_post = BackupDraftPost.find_by(user_id: user.id, key: "xyz").post

      expect(draft_post.revisions.count).to eq(0)

      freeze_time half_grace.from_now

      # this should trigger a post revision as 10 minutes have passed
      draft["reply"] = "hello"
      Draft.set(user, "xyz", seq, draft.to_json)

      draft_topic = BackupDraftTopic.find_by(user_id: user.id)
      expect(draft_topic.topic.posts_count).to eq(2)

      draft_post.reload
      expect(draft_post.revisions.count).to eq(1)
    end
  end

  it "can get a draft by user" do
    Draft.set(user, "test", 0, "data")
    expect(Draft.get(user, "test", 0)).to eq "data"
  end

  it "uses the user id and key correctly" do
    Draft.set(user, "test", 0, "data")
    expect(Draft.get(Fabricate(:user), "test", 0)).to eq nil
  end

  it "gives the same result for draft keys that reference an inaccessible or missing topic" do
    topic = Fabricate(:private_message_topic)
    keys = [
      "topic_#{topic.id}",
      "topic_#{topic.id}_post_1",
      "topic_#{topic.id + 1}",
      "topic_#{"9" * 33}",
    ]
    guardian = user.guardian

    keys.each do |key|
      expect { Draft.read(guardian:, key:, sequence: 1) }.to raise_error(Draft::OutOfSequence)
      Draft.set(user, key, 0, { reply: "draft content" }.to_json)
      expect(Draft.read(guardian:, key:)).to be_nil
    end
  end

  it "requires current membership to change requester-only personal message drafts" do
    requester = Fabricate(:admin)
    topic = Fabricate(:private_message_topic, recipient: requester)
    key = topic.draft_key
    arguments = { guardian: requester.guardian, key:, requester_only: true }
    sequence = Draft.write(**arguments, reply: "Own personal draft", include_private_messages: true)
    expect(Draft.find_by!(user: requester, draft_key: key).parsed_data["archetypeId"]).to eq(
      Archetype.private_message,
    )

    allow(DraftSequence).to receive(
      :with_locked_sequence,
    ).and_wrap_original do |lock, *args, &block|
      topic.topic_allowed_users.where(user: requester).delete_all
      lock.call(*args, &block)
    end
    expect { Draft.delete_for_user(**arguments, sequence:) }.to raise_error(Draft::TopicNotFound)
    expect(Draft.where(user: requester, draft_key: key)).to exist
  end

  it "preserves a replacement draft with the same sequence when deleting an earlier draft" do
    key = Draft::NEW_TOPIC
    sequence = Draft.set(user, key, 0, { reply: "First draft" }.to_json)
    drafts = Draft.where(user:, draft_key: key)
    replacement = nil
    allow(DraftSequence).to receive(
      :with_locked_sequence,
    ).and_wrap_original do |lock, *args, &block|
      drafts.destroy_all
      replacement = drafts.create!(sequence:, data: { reply: "Replacement draft" }.to_json)
      lock.call(*args, &block)
    end

    expect do Draft.delete_for_user(guardian: user.guardian, key:, sequence:) end.to raise_error(
      Draft::OutOfSequence,
    )
    expect(drafts).to contain_exactly(replacement)
  end

  it "overwrites draft data correctly" do
    seq = Draft.set(user, "test", 0, "data")
    seq = Draft.set(user, "test", seq, "new data")
    expect(Draft.get(user, "test", seq)).to eq "new data"
  end

  it "increments the sequence on every save" do
    seq = Draft.set(user, "test", 0, "data")
    expect(seq).to eq(0)
    seq = Draft.set(user, "test", 0, "data")
    expect(seq).to eq(1)
  end

  it "clears drafts on request" do
    Draft.set(user, "test", 0, "data")
    Draft.clear(user, "test", 0)
    expect(Draft.get(user, "test", 0)).to eq nil
  end

  it "cross-checks the DraftSequence table" do
    Draft.set(user, "test", 0, "old")
    expect(Draft.get(user, "test", 0)).to eq "old"

    DraftSequence.next!(user, "test")
    seq = DraftSequence.next!(user, "test")
    expect(seq).to eq(2)

    expect do Draft.set(user, "test", seq - 1, "error") end.to raise_error(Draft::OutOfSequence)

    expect do Draft.set(user, "test", seq + 1, "error") end.to raise_error(Draft::OutOfSequence)

    Draft.set(user, "test", seq, "data")
    expect(Draft.get(user, "test", seq)).to eq "data"

    expect do expect(Draft.get(user, "test", seq - 1)).to eq "data" end.to raise_error(
      Draft::OutOfSequence,
    )

    expect do expect(Draft.get(user, "test", seq + 1)).to eq "data" end.to raise_error(
      Draft::OutOfSequence,
    )
  end

  it "disregards an old draft when the sequence decreases" do
    Draft.set(user, "test", 0, "data")
    DraftSequence.next!(user, "test")
    Draft.set(user, "test", 1, "hello")

    expect do Draft.set(user, "test", 0, "foo") end.to raise_error(Draft::OutOfSequence)

    expect do Draft.get(user, "test", 0) end.to raise_error(Draft::OutOfSequence)

    expect(Draft.get(user, "test", 1)).to eq "hello"
  end

  it "disregards the draft sequence when force_save is true" do
    Draft.set(user, "test", 0, "data")
    DraftSequence.next!(user, "test")
    Draft.set(user, "test", 1, "hello")

    seq = Draft.set(user, "test", 0, "foo", nil, force_save: true)
    expect(seq).to eq(2)
  end

  it "can cleanup old drafts" do
    Draft.set(user, topic_key_1, 0, "draft")

    Draft.cleanup!
    expect(Draft.count).to eq 1
    expect(user.user_stat.draft_count).to eq(1)

    seq = DraftSequence.next!(user, topic_key_1)

    Draft.set(user, topic_key_1, seq, "updated draft")
    DraftSequence.update_all("sequence = sequence + 1")

    draft = Draft.first
    draft.upload_references << UploadReference.create!(target: draft, upload: Fabricate(:upload))

    expect(UploadReference.where(target_type: "Draft").count).to eq(1)

    Draft.cleanup!

    expect(Draft.count).to eq 0
    expect(user.reload.user_stat.draft_count).to eq(0)
    expect(UploadReference.where(target_type: "Draft").count).to eq(0)

    Draft.set(Fabricate(:user), topic_key_1, 0, "draft")

    Draft.cleanup!

    expect(Draft.count).to eq 1

    # should cleanup drafts more than 180 days old
    SiteSetting.delete_drafts_older_than_n_days = 180

    Draft.last.update_columns(updated_at: 200.days.ago)
    Draft.cleanup!
    expect(Draft.count).to eq 0
  end

  it "updates draft count when a draft is created or destroyed" do
    Draft.set(Fabricate(:user), topic_key_1, 0, "data")

    messages =
      MessageBus.track_publish("/user-drafts/#{user.id}") do
        Draft.set(user, topic_key_1, 0, "data")
      end

    expect(messages.first.data[:draft_count]).to eq(1)
    expect(messages.first.user_ids).to contain_exactly(user.id)

    messages =
      MessageBus.track_publish("/user-drafts/#{user.id}") { Draft.where(user: user).destroy_all }

    expect(messages.first.data[:draft_count]).to eq(0)
    expect(messages.first.user_ids).to contain_exactly(user.id)
  end

  describe "#stream" do
    fab!(:public_post, :post)
    let(:public_topic) { public_post.topic }

    let(:stream) { Draft.stream(user: user) }

    it "includes the correct number of drafts in the stream" do
      Draft.set(user, "test", 0, '{"reply":"hey.","action":"createTopic","title":"Hey"}')
      Draft.set(user, "test2", 0, '{"reply":"howdy"}')
      expect(stream.count).to eq(2)
    end

    it "includes the expected topic ID for a draft reply in the stream" do
      Draft.set(user, "topic_#{public_topic.id}", 0, '{"reply":"hi"}')
      draft_row = stream.first
      expect(draft_row.topic_id).to eq(public_topic.id)
    end

    it "includes the expected draft username in the stream" do
      Draft.set(user, "topic_#{public_topic.id}", 0, '{"reply":"hey"}')
      draft_row = stream.first
      expect(draft_row.user.username).to eq(user.username)
    end

    it "does not return drafts with stale sequences" do
      draft_key = "topic_#{public_topic.id}"

      # Create a draft and advance the sequence to make it stale
      # We insert directly to simulate an edge case where the draft wasn't cleaned up
      Draft.create!(user: user, draft_key: draft_key, data: '{"reply":"stale draft"}', sequence: 0)
      DraftSequence.create!(user_id: user.id, draft_key: draft_key, sequence: 5)

      expect(stream).to be_empty
    end
  end

  describe "multiple drafts" do
    it "allows new topic draft when a topic draft exists" do
      Draft.set(user, topic_key_1, 0, "topic draft 1")
      Draft.set(user, topic_key_2, 0, "topic draft 2")
      seq_1 = DraftSequence.current(user, topic_key_1)
      seq_2 = DraftSequence.current(user, topic_key_2)

      expect(Draft.get(user, topic_key_1, seq_1)).to eq "topic draft 1"
      expect(Draft.get(user, topic_key_2, seq_2)).to eq "topic draft 2"
      expect(Draft.count).to eq 2
    end

    it "allows new pm draft when a pm draft exists" do
      Draft.set(user, pm_key_1, 0, "pm draft 1")
      Draft.set(user, pm_key_2, 0, "pm draft 2")
      seq_1 = DraftSequence.current(user, pm_key_1)
      seq_2 = DraftSequence.current(user, pm_key_2)

      expect(Draft.get(user, pm_key_1, seq_1)).to eq "pm draft 1"
      expect(Draft.get(user, pm_key_2, seq_2)).to eq "pm draft 2"
      expect(Draft.count).to eq 2
    end

    it "allows both topic drafts and PM drafts" do
      Draft.set(user, topic_key_1, 0, "my topic draft 1")
      Draft.set(user, topic_key_2, 0, "my topic draft 2")
      Draft.set(user, pm_key_1, 0, "my pm draft 1")
      Draft.set(user, pm_key_2, 0, "my pm draft 2")

      new_topic =
        Fabricate(:topic, user: user, archetype: Archetype.private_message, category_id: nil)
      new_pm = Fabricate(:private_message_topic, user: user)

      topic_seq_1 = DraftSequence.current(new_topic.user, topic_key_1)
      topic_seq_2 = DraftSequence.current(new_topic.user, topic_key_2)
      pm_seq_1 = DraftSequence.current(new_pm.user, pm_key_1)
      pm_seq_2 = DraftSequence.current(new_pm.user, pm_key_2)

      expect(Draft.get(user, topic_key_1, topic_seq_1)).to eq "my topic draft 1"
      expect(Draft.get(user, topic_key_2, topic_seq_2)).to eq "my topic draft 2"
      expect(Draft.get(user, pm_key_1, pm_seq_1)).to eq "my pm draft 1"
      expect(Draft.get(user, pm_key_2, pm_seq_2)).to eq "my pm draft 2"
      expect(Draft.count).to eq 4
    end

    it "nukes the post draft when a post is created" do
      topic = Fabricate(:topic)

      Draft.set(user, topic.draft_key, 0, "hello")

      p =
        PostCreator.new(
          user,
          raw: Fabricate.build(:post).raw,
          topic_id: topic.id,
          advance_draft: true,
        ).create

      expect(
        Draft.get(p.user, p.topic.draft_key, DraftSequence.current(p.user, p.topic.draft_key)),
      ).to eq nil
    end

    it "nukes the post draft when a post is revised" do
      Draft.set(post.user, post.topic.draft_key, 0, "hello")
      post.revise(post.user, raw: "another test")
      s = DraftSequence.current(post.user, post.topic.draft_key)
      expect(Draft.get(post.user, post.topic.draft_key, s)).to eq nil
    end

    it "increases revision each time you set" do
      Draft.set(user, topic_key_1, 0, "hello")
      Draft.set(user, topic_key_1, 0, "goodbye")

      expect(Draft.count).to eq 1
      expect(Draft.find_by(user_id: user.id, draft_key: topic_key_1).revisions).to eq(2)
    end

    it "handles owner switching gracefully" do
      draft_seq = Draft.set(user, "new_topic", 0, "hello", _owner = "ABCDEF")
      expect(draft_seq).to eq(0)

      draft_seq = Draft.set(user, "new_topic", 0, "hello world", _owner = "HIJKL")
      expect(draft_seq).to eq(1)

      draft_seq = Draft.set(user, "new_topic", 1, "hello world", _owner = "HIJKL")
      expect(draft_seq).to eq(2)
    end

    it "can correctly preload drafts" do
      Draft.set(
        user,
        "#{Draft::EXISTING_TOPIC}#{post.topic_id}",
        0,
        { raw: "hello", postId: post.id }.to_json,
      )

      drafts = Draft.where(user_id: user.id).to_a

      Draft.preload_data(drafts, user)

      expect(drafts[0].topic_preloaded?).to eq(true)
      expect(drafts[0].topic.id).to eq(post.topic_id)

      expect(drafts[0].post_preloaded?).to eq(true)
      expect(drafts[0].post.id).to eq(post.id)
    end
  end

  it { is_expected.to validate_length_of(:draft_key).is_at_most(40) }
end

RSpec.describe Draft, ".set" do
  self.use_transactional_tests = false

  let!(:user) { Fabricate(:user) }
  let(:key) { Draft::NEW_TOPIC }

  after do
    Draft.where(user:).destroy_all
    DraftSequence.where(user_id: user.id).delete_all
    user.destroy!
  end

  def save_concurrently(sequence, keys: [key, key], &writer)
    ready = Queue.new
    proceed = Queue.new
    allow(Draft).to receive(:with_save_lock).and_wrap_original do |lock, *args, **kwargs, &save|
      ready << true
      raise "Timed out waiting to save a draft" unless proceed.pop(timeout: 10)
      lock.call(*args, **kwargs, &save)
    end

    user_id = user.id
    pool = Draft.connection_pool
    pool.release_connection
    threads =
      keys
        .zip(%w[first second])
        .map do |draft_key, text|
          Thread.new do
            pool.with_connection do
              data = { reply: text }.to_json
              current_user = User.find(user_id)
              saved_sequence =
                if writer
                  writer.call(current_user, draft_key, text)
                else
                  Draft.set(current_user, draft_key, sequence, data)
                end
              { sequence: saved_sequence, data: }
            rescue Draft::OutOfSequence
              { conflict: true }
            rescue Draft::LimitExceeded
              { limit_reached: true }
            end
          end
        end

    2.times { expect(ready.pop(timeout: 5)).to eq(true) }
    2.times { proceed << true }
    threads.map do |thread|
      raise "Timed out saving a draft" unless thread.join(10)
      thread.value
    end
  ensure
    threads&.each(&:kill)
    threads&.each(&:join)
  end

  it "accepts only one concurrent first save and preserves its sequence" do
    results = save_concurrently(0)

    expect(results).to contain_exactly({ conflict: true }, include(sequence: 0))
    expect(Draft.get(user, key, 0)).to eq(results.find { |result| result.key?(:data) }.fetch(:data))
  end

  it "accepts only one concurrent edit of the same saved sequence" do
    sequence = Draft.set(user, key, 0, { reply: "original" }.to_json)
    results = save_concurrently(sequence)

    expect(results).to contain_exactly({ conflict: true }, include(sequence: sequence + 1))
    updated_sequence = DraftSequence.current(user, key)
    expect(updated_sequence).to eq(sequence + 1)
    expect(Draft.get(user, key, updated_sequence)).to eq(
      results.find { |result| result.key?(:data) }.fetch(:data),
    )
  end

  it "shares draft creation capacity between the composer and tools" do
    SiteSetting.max_drafts_per_user = 1
    composer_key = "composer_draft"
    agent_key = "agent_draft"
    results =
      save_concurrently(0, keys: [composer_key, agent_key]) do |user, draft_key, text|
        if draft_key == composer_key
          Draft.set(user, draft_key, 0, { reply: text }.to_json)
        else
          Draft.write(guardian: user.guardian, key: draft_key, reply: text)
        end
      end

    expect(results).to contain_exactly({ limit_reached: true }, include(sequence: 0))
    expect(Draft.where(user:).count).to eq(1)
  end
end
