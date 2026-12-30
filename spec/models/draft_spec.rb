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

  describe "discarding" do
    let(:key) { "topic_#{post.topic_id}" }
    let(:content) { { reply: "a long reply worth keeping" }.to_json }

    def discard(user, key)
      Draft.clear(user, key, DraftSequence.current(user, key))
    end

    it "keeps a discarded draft out of reads, the stream and the draft count" do
      Draft.set(user, key, 0, content)
      discard(user, key)

      draft = Draft.find_by(user: user, draft_key: key)
      expect(draft.deleted_at).to be_present
      expect(Draft.get(user, key, 0)).to be_nil
      expect(Draft.stream(user: user)).to be_empty
      expect(user.user_stat.reload.draft_count).to eq(0)
    end

    it "keeps the uploads referenced by a discarded draft" do
      upload = Fabricate(:upload)
      Draft.set(user, key, 0, { reply: "![image](#{upload.short_url})" }.to_json)
      discard(user, key)

      expect(UploadReference.where(target_type: "Draft", upload_id: upload.id)).to exist
    end

    it "deletes drafts without content right away" do
      Draft.set(user, key, 0, { reply: " " }.to_json)
      discard(user, key)

      expect(Draft.where(user: user)).to be_empty
    end

    it "deletes drafts with data that is not an object" do
      Draft.set(user, key, 0, "[1]")
      discard(user, key)

      expect(Draft.where(user: user)).to be_empty
    end

    it "deletes drafts right away when retention is disabled" do
      SiteSetting.discarded_drafts_retention_days = 0
      Draft.set(user, key, 0, content)
      discard(user, key)

      expect(Draft.where(user: user)).to be_empty
    end

    it "allows a new draft with the same key next to discarded ones" do
      Draft.set(user, key, 0, content)
      discard(user, key)
      Draft.set(user, key, 0, { reply: "second" }.to_json)
      discard(user, key)

      sequence = Draft.set(user, key, 0, { reply: "third" }.to_json)

      expect(Draft.get(user, key, sequence)).to eq({ reply: "third" }.to_json)
      expect(Draft.discarded.where(user: user, draft_key: key).count).to eq(2)
    end

    it "evicts the oldest discarded drafts beyond max_drafts_per_user" do
      SiteSetting.max_drafts_per_user = 2
      upload = Fabricate(:upload)

      Draft.set(user, "new_topic_1", 0, { reply: "![image](#{upload.short_url})" }.to_json)
      freeze_time(3.days.ago) { discard(user, "new_topic_1") }
      Draft.set(user, "new_topic_2", 0, content)
      freeze_time(2.days.ago) { discard(user, "new_topic_2") }
      Draft.set(user, "new_topic_3", 0, content)
      discard(user, "new_topic_3")

      expect(Draft.discarded.where(user: user).pluck(:draft_key)).to contain_exactly(
        "new_topic_2",
        "new_topic_3",
      )
      expect(UploadReference.where(target_type: "Draft", upload_id: upload.id)).not_to exist
    end

    it "keeps discarded drafts when the user posts or drafts are cleaned up" do
      Draft.set(user, key, 0, content)
      discard(user, key)
      Draft.discarded.update_all(updated_at: 1.year.ago)

      DraftSequence.next!(user, key)
      Draft.cleanup!

      expect(Draft.discarded.where(user: user)).to exist
    end

    it "saves a draft whose sequence is ahead of the draft sequence" do
      # left behind by user merges that didn't reconcile sequences
      DraftSequence.next!(user, key)
      Draft.create!(user: user, draft_key: key, data: content, sequence: 3)

      sequence = Draft.set(user, key, 1, { reply: "edited" }.to_json)

      expect(sequence).to eq(2)
      expect(Draft.get(user, key, 2)).to eq({ reply: "edited" }.to_json)
    end

    it "keeps a draft restorable when a permanent clear loaded it before a discard" do
      Draft.set(user, key, 0, content)
      sequence = DraftSequence.current(user, key)

      discarded = false
      allow(Draft).to receive(:transaction).and_wrap_original do |original, *args, **kwargs, &block|
        if !discarded
          discarded = true
          Draft.live.where(user: user, draft_key: key).update_all(deleted_at: Time.zone.now)
        end
        original.call(*args, **kwargs, &block)
      end

      Draft.clear(user, key, sequence, permanent: true)

      expect(Draft.discarded.where(user: user, draft_key: key)).to exist
    end

    it "rejects a permanent clear interrupted by a discard and restore" do
      sequence = Draft.set(user, key, 0, content)
      interrupted = false
      allow(Draft).to receive(:transaction).and_wrap_original do |original, *args, **kwargs, &block|
        unless interrupted
          interrupted = true
          discard(user, key)
          Draft.discarded.find_by!(user:, draft_key: key).restore!
        end
        original.call(*args, **kwargs, &block)
      end

      expect { Draft.clear(user, key, sequence, permanent: true) }.to raise_error(
        Draft::OutOfSequence,
      )
      expect(Draft.get(user, key, sequence + 1)).to eq(content)
    end

    it "rejects a save into a draft discarded after the save read it" do
      sequence = Draft.set(user, key, 0, content)

      discarded = false
      allow(DB).to receive(:query_single).and_wrap_original do |original, *args, **kwargs|
        result = original.call(*args, **kwargs)
        if !discarded
          discarded = true
          Draft.live.where(user: user, draft_key: key).update_all(deleted_at: Time.zone.now)
        end
        result
      end

      expect { Draft.set(user, key, sequence, { reply: "late" }.to_json) }.to raise_error(
        Draft::OutOfSequence,
      )
      expect(Draft.discarded.find_by(user: user, draft_key: key).data).to eq(content)
    end

    describe "#restore!" do
      it "brings the draft back with a new sequence" do
        Draft.set(user, key, 0, content)
        discard(user, key)
        DraftSequence.next!(user, key)

        Draft.discarded.find_by(user: user).restore!

        sequence = DraftSequence.current(user, key)
        expect(sequence).to eq(2)
        expect(Draft.get(user, key, sequence)).to eq(content)
        expect(user.user_stat.reload.draft_count).to eq(1)
      end

      it "rejects stale saves after restoring an earlier discarded version" do
        Draft.set(user, key, 0, content)
        discard(user, key)
        original = Draft.discarded.find_by!(user: user, draft_key: key)
        stale_sequence = Draft.set(user, key, 0, { reply: "second version" }.to_json)
        discard(user, key)

        original.restore!

        expect do
          Draft.set(user, key, stale_sequence, { reply: "late save" }.to_json)
        end.to raise_error(Draft::OutOfSequence)
        expect(Draft.get(user, key, original.sequence)).to eq(content)
      end

      it "rejects a save that read the sequence before a concurrent restore" do
        Draft.set(user, key, 0, content)
        discard(user, key)
        discarded = Draft.discarded.find_by!(user: user, draft_key: key)
        stale_sequence = DraftSequence.current(user, key)

        restored = false
        allow(DB).to receive(:query_single).and_wrap_original do |original, *args, **kwargs|
          result = original.call(*args, **kwargs)
          if !restored
            restored = true
            discarded.restore!
          end
          result
        end

        expect do
          Draft.set(user, key, stale_sequence, { reply: "stale tab" }.to_json)
        end.to raise_error(Draft::OutOfSequence)
        expect(Draft.get(user, key, DraftSequence.current(user, key))).to eq(content)
      end

      it "rejects a save of a live draft that was discarded and restored meanwhile" do
        sequence = Draft.set(user, key, 0, content)

        restored = false
        allow(DB).to receive(:query_single).and_wrap_original do |original, *args, **kwargs|
          result = original.call(*args, **kwargs)
          if !restored
            restored = true
            discard(user, key)
            Draft.discarded.find_by!(user: user, draft_key: key).restore!
          end
          result
        end

        expect { Draft.set(user, key, sequence, { reply: "stale tab" }.to_json) }.to raise_error(
          Draft::OutOfSequence,
        )
        expect(Draft.get(user, key, DraftSequence.current(user, key))).to eq(content)
      end

      it "keeps the newer sequence when a stale save of a live draft is rejected" do
        sequence = Draft.set(user, key, 0, content)

        saved_elsewhere = false
        allow(DB).to receive(:query_single).and_wrap_original do |original, *args, **kwargs|
          result = original.call(*args, **kwargs)
          if !saved_elsewhere
            saved_elsewhere = true
            newer = Draft.set(user, key, sequence, { reply: "other tab" }.to_json)
            Draft.set(user, key, newer, { reply: "other tab again" }.to_json)
          end
          result
        end

        expect { Draft.set(user, key, sequence, { reply: "stale tab" }.to_json) }.to raise_error(
          Draft::OutOfSequence,
        )
        expect(DraftSequence.current(user, key)).to eq(sequence + 2)
        expect(Draft.get(user, key, sequence + 2)).to eq({ reply: "other tab again" }.to_json)
      end

      it "reports a draft purged after it was loaded as missing" do
        Draft.set(user, key, 0, content)
        discard(user, key)
        discarded = Draft.discarded.find_by!(user: user, draft_key: key)
        Draft.where(id: discarded.id).delete_all

        expect { discarded.restore! }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it "reports a conflict when the draft was already restored" do
        Draft.set(user, key, 0, content)
        discard(user, key)
        stale = Draft.discarded.find_by!(user: user, draft_key: key)
        Draft.find(stale.id).restore!

        expect { stale.restore! }.to raise_error(Draft::RestoreConflict)
      end

      it "replaces a live draft the user can no longer see" do
        Draft.set(user, key, 0, content)
        discard(user, key)
        discarded = Draft.discarded.find_by!(user: user, draft_key: key)
        Draft.set(user, key, 0, { reply: "autosave racing the post" }.to_json)
        # posting bumped the sequence after the autosave read it
        DraftSequence.upsert(
          { user_id: user.id, draft_key: key, sequence: 1 },
          unique_by: %i[user_id draft_key],
        )

        discarded.restore!

        expect(Draft.get(user, key, DraftSequence.current(user, key))).to eq(content)
        expect(Draft.live.where(user: user, draft_key: key).count).to eq(1)
      end

      it "refuses to replace a live draft with the same key" do
        Draft.set(user, key, 0, content)
        discard(user, key)
        Draft.set(user, key, 0, { reply: "newer" }.to_json)

        expect { Draft.discarded.find_by(user: user).restore! }.to raise_error(
          Draft::RestoreConflict,
        )
        expect(Draft.get(user, key, 0)).to eq({ reply: "newer" }.to_json)
      end
    end

    describe ".purge_discarded!" do
      it "keeps a candidate discarded again after restoration with its upload references" do
        SiteSetting.discarded_drafts_retention_days = 7
        upload = Fabricate(:upload)
        Draft.set(user, key, 0, { reply: "![image](#{upload.short_url})" }.to_json)
        freeze_time(8.days.ago) { discard(user, key) }
        draft = Draft.discarded.find_by!(user: user, draft_key: key)

        interleaved = false
        allow(DB).to receive(:query_single).and_wrap_original do |original, *args|
          if !interleaved && args.first.include?("DELETE FROM drafts")
            interleaved = true
            draft.restore!
            discard(user, key)
          end
          original.call(*args)
        end

        Draft.purge_discarded!

        expect(Draft.discarded.where(id: draft.id)).to exist
        expect(UploadReference.where(target_type: "Draft", target_id: draft.id)).to exist
      end

      it "deletes discarded drafts past the retention window with their upload references" do
        SiteSetting.discarded_drafts_retention_days = 3
        upload = Fabricate(:upload)

        Draft.set(user, "#{key}_old", 0, { reply: "![image](#{upload.short_url})" }.to_json)
        Draft.set(user, key, 0, content)
        freeze_time 4.days.ago do
          discard(user, "#{key}_old")
        end
        discard(user, key)

        Draft.purge_discarded!

        expect(Draft.discarded.pluck(:draft_key)).to contain_exactly(key)
        expect(UploadReference.where(target_type: "Draft", upload_id: upload.id)).not_to exist
      end

      it "keeps the upload references of a draft restored while it is being purged" do
        SiteSetting.discarded_drafts_retention_days = 3
        upload = Fabricate(:upload)
        Draft.set(user, key, 0, { reply: "![image](#{upload.short_url})" }.to_json)
        freeze_time(4.days.ago) { discard(user, key) }
        draft = Draft.discarded.find_by(user: user)

        restored = false
        allow(DB).to receive(:query_single).and_wrap_original do |original, *args|
          if !restored && args.first.include?("DELETE FROM drafts")
            restored = true
            draft.restore!
          end
          original.call(*args)
        end

        Draft.purge_discarded!

        expect(Draft.live.where(id: draft.id)).to exist
        expect(UploadReference.where(target_type: "Draft", target_id: draft.id)).to exist
      end
    end
  end

  it { is_expected.to validate_length_of(:draft_key).is_at_most(40) }
end
