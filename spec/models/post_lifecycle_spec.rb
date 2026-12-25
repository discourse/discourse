# frozen_string_literal: true

RSpec.describe Post do
  fab!(:coding_horror) { Fabricate(:coding_horror, refresh_auto_groups: true) }
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

  let(:upload_path) { Discourse.store.upload_path }
  let(:topic) { Fabricate(:topic, user: user) }

  before { Oneboxer.stubs :onebox }

  describe "#rebake!" do
    it "rebakes a post correctly" do
      post = create_post
      expect(post.baked_at).not_to eq(nil)
      first_baked = post.baked_at
      first_cooked = post.cooked

      DB.exec("UPDATE posts SET cooked = 'frogs' WHERE id = ?", [post.id])
      post.reload

      post.expects(:publish_change_to_clients!).with(:rebaked)

      result = post.rebake!

      expect(post.baked_at).not_to eq_time(first_baked)
      expect(post.cooked).to eq(first_cooked)
      expect(result).to eq(true)
    end

    it "updates the topic excerpt at the same time if it is the OP" do
      post = create_post
      post.topic.update(excerpt: "test")
      DB.exec("UPDATE posts SET cooked = 'frogs' WHERE id = ?", [post.id])
      post.reload
      result = post.rebake!
      post.topic.reload
      expect(post.topic.excerpt).not_to eq("test")
    end

    it "does not update the topic excerpt if the post is not the OP" do
      post = create_post
      post2 = create_post
      post.topic.update(excerpt: "test")
      result = post2.rebake!
      post.topic.reload
      expect(post.topic.excerpt).to eq("test")
    end

    it "updates the category description when rebaking a category description topic" do
      category = Fabricate(:category_with_definition)
      first_post = category.topic.first_post
      first_post.revise(first_post.user, { raw: "Original description" })
      expect(category.reload.description).to include("Original description")

      first_post.update_column(:raw, "Updated description")
      first_post.rebake!

      expect(category.reload.description).to include("Updated description")
    end

    it "works with posts in deleted topics" do
      post = create_post
      post.topic.trash!
      post.reload
      post.rebake!
    end

    it "does not publish to clients when invalidating oneboxes" do
      post = create_post
      post.expects(:publish_change_to_clients!).never
      post.rebake!(invalidate_oneboxes: true)
    end

    context "with content localization enabled" do
      before { SiteSetting.content_localization_enabled = true }

      it "enqueues a recook of each translation" do
        post = create_post
        localization =
          Fabricate(:post_localization, post: post, locale: "ja", raw: "孫子", cooked: "stale")

        expect_enqueued_with(
          job: :process_localized_cooked,
          args: {
            post_localization_id: localization.id,
            recook: true,
          },
        ) { post.rebake! }
      end

      it "refreshes the translation's cooked HTML from its raw" do
        Jobs.run_immediately!
        post = create_post
        localization =
          Fabricate(:post_localization, post: post, locale: "ja", raw: "孫子", cooked: "stale")

        post.rebake!

        expect(localization.reload.cooked).to include("孫子")
        expect(localization.cooked).not_to eq("stale")
      end

      it "does not re-translate the localization raw" do
        Jobs.run_immediately!
        post = create_post
        localization =
          Fabricate(:post_localization, post: post, locale: "ja", raw: "孫子", cooked: "stale")

        post.rebake!

        expect(localization.reload.raw).to eq("孫子")
      end
    end

    it "does not publish to clients when skip_publish_rebaked_changes is true" do
      post = create_post
      post.expects(:publish_change_to_clients!).never
      post.rebake!(skip_publish_rebaked_changes: true)
    end

    it "uses inline onebox cache by default" do
      Jobs.run_immediately!
      stub_request(:get, "http://testonebox.com/vvf").to_return(status: 200, body: <<~HTML)
        <html><head>
          <title>hello this is Testonebox!</title>
        </head></html>
      HTML
      post = create_post(raw: <<~POST).reload
        hello inline onebox http://testonebox.com/vvf
      POST
      expect(post.cooked).to include("hello this is Testonebox!")

      stub_request(:get, "http://testonebox.com/vvf").to_return(status: 200, body: <<~HTML)
        <html><head>
          <title>hello this is updated Testonebox!</title>
        </head></html>
      HTML
      post.rebake!
      expect(post.reload.cooked).to include("hello this is Testonebox!")
    ensure
      InlineOneboxer.invalidate("http://testonebox.com/vvf")
    end

    it "passing invalidate_oneboxes: true ignores inline onebox cache" do
      Jobs.run_immediately!
      stub_request(:get, "http://testonebox.com/vvf22").to_return(status: 200, body: <<~HTML)
        <html><head>
          <title>hello this is Testonebox!</title>
        </head></html>
      HTML
      post = create_post(raw: <<~POST).reload
        hello inline onebox http://testonebox.com/vvf22
      POST
      expect(post.cooked).to include("hello this is Testonebox!")

      stub_request(:get, "http://testonebox.com/vvf22").to_return(status: 200, body: <<~HTML)
        <html><head>
          <title>hello this is updated Testonebox!</title>
        </head></html>
      HTML
      post.rebake!(invalidate_oneboxes: true)
      expect(post.reload.cooked).to include("hello this is updated Testonebox!")
    ensure
      InlineOneboxer.invalidate("http://testonebox.com/vvf22")
    end
  end

  describe "#set_owner" do
    fab!(:post)
    fab!(:admin)
    fab!(:new_user, :user)

    it "changes a post's owner correctly" do
      post.set_owner(coding_horror, Discourse.system_user)
      post.reload

      expect(post.user).to eq(coding_horror)
      expect(post.revisions.size).to eq(1)
    end

    it "skips creating new post revision if skip_revision is true" do
      post.set_owner(coding_horror, Discourse.system_user, true)
      post.reload

      expect(post.user).to eq(coding_horror)
      expect(post.revisions.size).to eq(0)
    end

    it "uses default locale for edit reason" do
      I18n.locale = "de"

      post.set_owner(coding_horror, Discourse.system_user)
      post.reload

      expected_reason =
        I18n.with_locale(SiteSetting.default_locale) { I18n.t("change_owner.post_revision_text") }

      expect(post.edit_reason).to eq(expected_reason)
    end

    it "triggers a post_owner_changed event" do
      original_user = post.user

      events = DiscourseEvent.track_events { post.set_owner(new_user, admin) }

      change_event = events.find { |e| e[:event_name] == :post_owner_changed }

      expect(change_event).to be_present
      expect(change_event[:params][0]).to eq(post)
      expect(change_event[:params][1]).to eq(original_user)
      expect(change_event[:params][2]).to eq(new_user)
      expect(post.reload.user).to eq(new_user)
    end

    it "doesn't trigger an event when user remains the same" do
      same_user = post.user

      events = DiscourseEvent.track_events { post.set_owner(same_user, admin) }

      change_event = events.find { |e| e[:event_name] == :post_owner_changed }

      expect(change_event).to be_nil
    end

    it "returns true when ownership changes successfully" do
      result = post.set_owner(new_user, admin)
      expect(result).to eq(true)
    end
  end

  describe ".rebake_old" do
    it "finds posts that need rebaking" do
      post = create_post
      post.update_columns(baked_at: Time.new(2000, 1, 1), baked_version: -1)
      Post.rebake_old(100)

      post.reload
      expect(post.baked_at).to be > 1.day.ago

      baked = post.baked_at
      Post.rebake_old(100)
      post.reload
      expect(post.baked_at).to eq_time(baked)
    end

    it "rate-limits globally" do
      post1 = create_post
      post2 = create_post
      post3 = create_post

      Post.where(id: [post1.id, post2.id, post3.id]).update_all(baked_version: -1)

      global_setting :max_old_rebakes_per_15_minutes, 2

      RateLimiter.clear_all_global!
      RateLimiter.enable

      Post.rebake_old(100)

      expect(post3.reload.baked_version).not_to eq(-1)
      expect(post2.reload.baked_version).not_to eq(-1)
      expect(post1.reload.baked_version).to eq(-1)
    end
  end

  describe "#hide!" do
    fab!(:post)

    after { Discourse.redis.flushdb }

    it "clears the topic excerpt of a first post until the post is unhidden" do
      post.sync_first_post_caches
      excerpt = post.topic.excerpt

      post.hide!(PostActionType.types[:off_topic])
      post.sync_first_post_caches
      expect(post.topic.reload.excerpt).to be_nil

      post.unhide!
      expect(post.topic.reload.excerpt).to eq(excerpt)
    end

    it "clears localized topic excerpts of a first post until the post is unhidden" do
      post_localization = Fabricate(:post_localization, post: post, locale: "ja")
      topic_localization = Fabricate(:topic_localization, topic: post.topic, locale: "ja")
      topic_localization.update_excerpt(cooked: post_localization.cooked)
      excerpt = topic_localization.excerpt

      post.hide!(PostActionType.types[:off_topic])
      expect(topic_localization.reload.excerpt).to be_nil

      post.unhide!
      expect(topic_localization.reload.excerpt).to eq(excerpt)
    end

    it "keeps the topic excerpt when a reply is hidden" do
      post.sync_first_post_caches
      reply = Fabricate(:post, topic: post.topic)

      expect { reply.hide!(PostActionType.types[:off_topic]) }.not_to change {
        post.topic.reload.excerpt
      }
    end

    it "does not run post validations" do
      PostValidator.any_instance.expects(:validate).never

      expect { post.hide!(PostActionType.types[:off_topic]) }.to change { post.reload.hidden }.from(
        false,
      ).to(true)
    end

    it "informs the user about a custom flag" do
      custom_flag = Fabricate(:flag, name: "custom flag")
      post.hide!(PostActionType.types[:custom_custom_flag])

      jobs = Jobs::SendSystemMessage.jobs
      expect(jobs.size).to eq(1)

      Jobs::SendSystemMessage.new.execute(jobs[0]["args"][0].with_indifferent_access)
      expect(Post.last.raw).to match("custom flag")

      custom_flag.destroy!
    end

    context "when the dsa_reporting_enabled site setting is enabled" do
      before do
        enable_dsa_reporting
        SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
      end

      it "includes appeal instructions in the hidden post notice" do
        custom_flag = Fabricate(:flag, name: "custom flag")
        post.hide!(PostActionType.types[:custom_custom_flag])

        jobs = Jobs::SendSystemMessage.jobs

        Jobs::SendSystemMessage.new.execute(jobs[0]["args"][0].with_indifferent_access)
        expect(Post.last.raw).to include("To appeal this decision, contact appeals@example.com")

        custom_flag.destroy!
      end
    end

    it "decreases user_stat topic_count for the first post" do
      expect do post.hide!(PostActionType.types[:off_topic]) end.to change {
        post.user.user_stat.reload.topic_count
      }.from(1).to(0)
    end

    it "decreases user_stat post_count" do
      post_2 = Fabricate(:post, topic: post.topic, user: post.user)

      expect do post_2.hide!(PostActionType.types[:off_topic]) end.to change {
        post_2.user.user_stat.reload.post_count
      }.from(1).to(0)
    end

    it "changes topic visible status to false if it is the first post" do
      t = post.topic
      expect(t.visible).to eq(true)

      post.hide!(PostActionType.types[:off_topic])

      t.reload
      expect(t.visible).to eq(false)
    end

    context "in a topic with multiple replies" do
      let!(:second_last_reply) do
        freeze_time 1.day.from_now
        create_post(topic:, user: coding_horror)
      end
      fab!(:user)
      let!(:last_reply) do
        freeze_time 2.days.from_now
        create_post(topic:, user:)
      end
      let!(:whisper_post) do
        freeze_time 3.days.from_now
        create_post(topic:, user: user, post_type: Post.types[:whisper])
      end

      before { topic.update_columns(bumped_at: 1.day.from_now) }

      it "does not reset the topic's bumped_at when hiding a whisper" do
        whisper_post.hide!(PostActionType.types[:off_topic])

        expect(topic.reload.bumped_at).to eq_time(1.day.from_now)
      end

      it "resets the topic's bumped_at when hiding the last visible reply" do
        last_reply.hide!(PostActionType.types[:off_topic])

        expect(topic.reload.bumped_at).to eq_time(second_last_reply.created_at)
      end

      it "does not reset the topic's bumped_at when hiding a reply that is not the last" do
        second_last_reply.hide!(PostActionType.types[:off_topic])

        expect(topic.reload.bumped_at).to eq_time(1.day.from_now)
      end
    end
  end

  describe "#unhide!" do
    fab!(:post)

    before { SiteSetting.unique_posts_mins = 5 }

    it "unhides the first post and makes the topic visible" do
      hidden_topic = Fabricate(:topic, visible: false)

      post = create_post(topic: hidden_topic)
      post.update_columns(hidden: true, hidden_at: Time.now, hidden_reason_id: 1)
      post.reload

      expect(post.hidden).to eq(true)

      post.expects(:publish_change_to_clients!).with(:acted)

      post.unhide!

      post.reload
      hidden_topic.reload

      expect(post.hidden).to eq(false)
      expect(hidden_topic.visible).to eq(true)
      expect(hidden_topic.visibility_reason_id).to eq(Topic.visibility_reasons[:op_unhidden])
    end

    it "does not unhide the topic for another visibility reason" do
      hidden_topic =
        Fabricate(
          :topic,
          visible: false,
          visibility_reason_id: Topic.visibility_reasons[:manually_unlisted],
        )
      post = create_post(topic: hidden_topic)
      post.update_columns(hidden: true, hidden_at: Time.now, hidden_reason_id: 1)
      post.reload

      expect(post.hidden).to eq(true)
      post.unhide!

      hidden_topic.reload
      expect(hidden_topic.visible).to eq(false)
    end

    it "increases user_stat topic_count for the first post" do
      post.hide!(PostActionType.types[:off_topic])

      expect do post.unhide! end.to change { post.user.user_stat.reload.topic_count }.from(0).to(1)
    end

    it "decreases user_stat post_count" do
      post_2 = Fabricate(:post, topic: post.topic, user: post.user)
      post_2.hide!(PostActionType.types[:off_topic])

      expect do post_2.unhide! end.to change { post_2.user.user_stat.reload.post_count }.from(0).to(
        1,
      )
    end

    it "allows staff to unhide posts containing media added by staff even if the author cannot embed" do
      SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]

      moderator = Fabricate(:moderator, refresh_auto_groups: true)
      low_trust_user = Fabricate(:user, trust_level: TrustLevel[0], refresh_auto_groups: true)

      post =
        create_post(
          user: low_trust_user,
          topic: Fabricate(:topic, user: low_trust_user),
          raw: "original content",
        )

      post.hide!(PostActionType.types[:off_topic])

      post.revise(moderator, raw: "updated with media ![img](http://example.com/image.png)")

      post.reload

      post.acting_user = moderator
      expect { post.unhide! }.not_to raise_error
      expect(post.reload.hidden).to eq(false)
    end

    it "prevents unhiding posts with embedded media when author lacks permission" do
      SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]

      moderator = Fabricate(:moderator, refresh_auto_groups: true)
      low_trust_user = Fabricate(:user, trust_level: TrustLevel[0], refresh_auto_groups: true)

      post =
        create_post(
          user: low_trust_user,
          topic: Fabricate(:topic, user: low_trust_user),
          raw: "original content",
        )

      post.hide!(PostActionType.types[:off_topic])

      post.revise(moderator, raw: "updated with media ![img](http://example.com/image.png)")

      post = Post.find(post.id)

      expect { post.unhide! }.to raise_error(ActiveRecord::RecordInvalid)
    end

    context "in a topic with multiple replies" do
      let!(:second_last_reply) do
        freeze_time 1.day.from_now
        create_post(topic:, user: coding_horror, hidden: true)
      end
      fab!(:user)
      let!(:last_reply) do
        freeze_time 2.days.from_now
        create_post(topic:, user:, hidden: true)
      end
      let!(:whisper_post) do
        freeze_time 3.days.from_now
        create_post(topic:, user: user, post_type: Post.types[:whisper], hidden: true)
      end

      before { topic.update_columns(bumped_at: 1.day.from_now) }

      it "does not reset the topic's bumped_at when unhiding a whisper" do
        whisper_post.unhide!

        expect(topic.reload.bumped_at).to eq_time(1.day.from_now)
      end

      it "resets the topic's bumped_at when unhiding the last visible reply" do
        # The setup bumped the topic through a different Topic instance.
        last_reply.topic.reload
        last_reply.unhide!

        expect(topic.reload.bumped_at).to eq_time(last_reply.created_at)
      end

      it "does not reset the topic's bumped_at when unhiding a reply that is not the last" do
        second_last_reply.unhide!

        expect(topic.reload.bumped_at).to eq_time(1.day.from_now)
      end
    end
  end

  it "unhides the post but keeps the topic unlisted" do
    hidden_topic = Fabricate(:topic, visible: false)
    create_post(topic: hidden_topic)
    second_post = create_post(topic: hidden_topic)

    second_post.update_columns(hidden: true, hidden_at: Time.now, hidden_reason_id: 1)
    second_post.expects(:publish_change_to_clients!).with(:acted)

    second_post.unhide!

    second_post.reload
    hidden_topic.reload

    expect(second_post.hidden).to eq(false)
    expect(hidden_topic.visible).to eq(false)
  end

  it "automatically orders post revisions by number ascending" do
    post = Fabricate(:post)
    post.revisions.create!(user_id: 1, post_id: post.id, number: 2)
    post.revisions.create!(user_id: 1, post_id: post.id, number: 1)
    expect(post.revisions.pluck(:number)).to eq([1, 2])
  end

  describe "video_thumbnails" do
    fab!(:video_upload) { Fabricate(:upload, extension: "mp4") }
    fab!(:image_upload, :upload)
    fab!(:image_upload_2, :upload)
    let(:base_url) { "#{Discourse.base_url_no_prefix}#{Discourse.base_path}" }
    let(:video_url) { "#{base_url}#{video_upload.url}" }

    let(:raw_video) { <<~RAW }
      <video width="100%" height="100%" controls>
        <source src="#{video_url}">
        <a href="#{video_url}">#{video_url}</a>
      </video>
      RAW

    let(:post) { Fabricate(:post, raw: raw_video) }

    before { SiteSetting.video_thumbnails_enabled = true }

    it "has a topic thumbnail" do
      Fabricate(:video_thumbnail, upload: video_upload, thumbnail_upload: image_upload)
      post.link_post_uploads

      post.topic.reload
      expect(post.topic.topic_thumbnails.length).to eq(1)
    end

    it "only applies for video uploads" do
      Fabricate(:video_thumbnail, upload: image_upload_2, thumbnail_upload: image_upload)
      post.link_post_uploads

      post.topic.reload
      expect(post.topic.topic_thumbnails.length).to eq(0)
    end

    it "does not overwrite existing thumbnails" do
      Fabricate(:video_thumbnail, upload: video_upload, thumbnail_upload: image_upload)
      post.topic.image_upload_id = image_upload_2.id
      post.topic.save!
      post.link_post_uploads

      post.topic.reload
      expect(post.topic.image_upload_id).to eq(image_upload_2.id)
    end

    it "does not create thumbnails when disabled" do
      SiteSetting.video_thumbnails_enabled = false
      Fabricate(:video_thumbnail, upload: video_upload, thumbnail_upload: image_upload)
      post.link_post_uploads

      post.topic.reload
      expect(post.topic.topic_thumbnails.length).to eq(0)
    end
  end

  describe "uploads" do
    fab!(:video_upload) { Fabricate(:upload, extension: "mp4") }
    fab!(:video_upload_2) { Fabricate(:upload, extension: "mp4") }
    fab!(:image_upload, :upload)
    fab!(:audio_upload) { Fabricate(:upload, extension: "ogg") }
    fab!(:attachment_upload) { Fabricate(:upload, extension: "csv") }
    fab!(:attachment_upload_2, :upload)
    fab!(:attachment_upload_3) { Fabricate(:upload, extension: nil) }

    let(:base_url) { "#{Discourse.base_url_no_prefix}#{Discourse.base_path}" }
    let(:video_url) { "#{base_url}#{video_upload.url}" }
    let(:video_2_url) { "#{base_url}#{video_upload_2.url}" }
    let(:audio_url) { "#{base_url}#{audio_upload.url}" }

    let(:raw_multiple) { <<~RAW }
      <a href="#{attachment_upload.url}">Link</a>
      [test|attachment](#{attachment_upload_2.short_url})
      [test3|attachment](#{attachment_upload_3.short_url})
      <img src="#{image_upload.url}">

      <video width="100%" height="100%" controls>
        <source src="#{video_url}">
        <a href="#{video_url}">#{video_url}</a>
      </video>

      <audio controls>
        <source src="#{audio_url}">
        <a href="#{audio_url}">#{audio_url}</a>
      </audio>

      <div class="video-placeholder-container" data-video-src="#{video_2_url}" dir="ltr" style="cursor: pointer;">
        <div class="video-placeholder-wrapper">
          <div class="video-placeholder-overlay">
            <svg class="fa d-icon d-icon-play svg-icon svg-string" xmlns="http://www.w3.org/2000/svg">
              <use href="#play"></use>
            </svg>
          </div>
        </div>
      </div>
      RAW

    let(:post) { Fabricate(:post, raw: raw_multiple) }

    it "removes post uploads on destroy" do
      post.link_post_uploads

      post.trash!
      expect(UploadReference.where(target_type: "Post").count).to eq(7)

      post.destroy!
      expect(UploadReference.where(target_type: "Post").count).to eq(0)
    end

    describe "#link_post_uploads" do
      it "finds all the uploads in the post" do
        post.link_post_uploads

        expect(UploadReference.where(target: post).pluck(:upload_id)).to contain_exactly(
          video_upload.id,
          video_upload_2.id,
          image_upload.id,
          audio_upload.id,
          attachment_upload.id,
          attachment_upload_2.id,
          attachment_upload_3.id,
        )
      end

      it "cleans the reverse index up for the current post" do
        post.link_post_uploads

        post_uploads_ids = post.upload_references.pluck(:id)

        post.link_post_uploads

        expect(post.reload.upload_references.pluck(:id)).to_not contain_exactly(post_uploads_ids)
      end

      context "when secure uploads is enabled" do
        before do
          setup_s3
          SiteSetting.authorized_extensions = "pdf|png|jpg|csv"
          SiteSetting.secure_uploads = true
        end

        it "sets the access_control_post_id on uploads in the post that don't already have the value set" do
          other_post = Fabricate(:post)
          video_upload.update(access_control_post_id: other_post.id)
          audio_upload.update(access_control_post_id: other_post.id)

          post.link_post_uploads

          image_upload.reload
          video_upload.reload
          expect(image_upload.access_control_post_id).to eq(post.id)
          expect(video_upload.access_control_post_id).not_to eq(post.id)
        end

        context "for custom emoji" do
          before { CustomEmoji.create(name: "meme", upload: image_upload) }

          it "never sets an access control post because they should not be secure" do
            post.link_post_uploads
            expect(image_upload.reload.access_control_post_id).to eq(nil)
          end
        end
      end
    end

    describe "#update_uploads_secure_status" do
      fab!(:user) { Fabricate(:user, trust_level: TrustLevel[0]) }

      let(:raw) { <<~RAW }
        <a href="#{attachment_upload.url}">Link</a>
        <img src="#{image_upload.url}">
        RAW

      before do
        Jobs.run_immediately!

        setup_s3
        SiteSetting.authorized_extensions = "pdf|png|jpg|csv"
        SiteSetting.secure_uploads = true

        attachment_upload.update!(original_filename: "hello.csv")

        stub_upload(attachment_upload)
        stub_upload(image_upload)
      end

      it "marks image and attachment uploads as secure in PMs when secure_uploads is ON" do
        SiteSetting.secure_uploads = true
        post =
          Fabricate(
            :post,
            raw: raw,
            user: user,
            topic: Fabricate(:private_message_topic, user: user),
          )
        post.link_post_uploads
        post.update_uploads_secure_status(source: "test")

        expect(
          UploadReference.where(target: post).joins(:upload).pluck(:upload_id, :secure),
        ).to contain_exactly([attachment_upload.id, true], [image_upload.id, true])
      end

      it "marks image uploads as not secure in PMs when when secure_uploads is ON" do
        SiteSetting.secure_uploads = false
        post =
          Fabricate(
            :post,
            raw: raw,
            user: user,
            topic: Fabricate(:private_message_topic, user: user),
          )
        post.link_post_uploads
        post.update_uploads_secure_status(source: "test")

        expect(
          UploadReference.where(target: post).joins(:upload).pluck(:upload_id, :secure),
        ).to contain_exactly([attachment_upload.id, false], [image_upload.id, false])
      end

      it "marks attachments as secure when relevant setting is enabled" do
        SiteSetting.secure_uploads = true
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        post =
          Fabricate(
            :post,
            raw: raw,
            user: user,
            topic: Fabricate(:topic, user: user, category: private_category),
          )
        post.link_post_uploads
        post.update_uploads_secure_status(source: "test")

        expect(
          UploadReference.where(target: post).joins(:upload).pluck(:upload_id, :secure),
        ).to contain_exactly([attachment_upload.id, true], [image_upload.id, true])
      end

      it "does not mark an upload as secure if it has already been used in a public topic" do
        post = Fabricate(:post, raw: raw, user: user, topic: Fabricate(:topic, user: user))
        post.link_post_uploads
        post.update_uploads_secure_status(source: "test")

        pm =
          Fabricate(
            :post,
            raw: raw,
            user: user,
            topic: Fabricate(:private_message_topic, user: user),
          )
        pm.link_post_uploads
        pm.update_uploads_secure_status(source: "test")

        expect(
          UploadReference.where(target: pm).joins(:upload).pluck(:upload_id, :secure),
        ).to contain_exactly([attachment_upload.id, false], [image_upload.id, false])
      end
    end
  end

  describe "topic updated_at" do
    let :topic do
      create_post.topic
    end

    def updates_topic_updated_at
      time = freeze_time 1.day.from_now
      result = yield

      topic.reload
      expect(topic.updated_at).to eq_time(time)

      result
    end

    it "updates topic updated_at for all topic-related events" do
      SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"

      post =
        updates_topic_updated_at do
          create_post(topic_id: topic.id, post_type: Post.types[:whisper])
        end

      updates_topic_updated_at do
        PostDestroyer.new(Discourse.system_user, post, context: "Automated testing").destroy
      end

      updates_topic_updated_at do
        PostDestroyer.new(Discourse.system_user, post, context: "Automated testing").recover
      end
    end
  end

  describe "have_uploads" do
    it "finds all posts containing the upload" do
      ids = []
      ids << Fabricate(
        :post,
        cooked: "A post with upload <img src='/#{upload_path}/1/defghijklmno.png'>",
      ).id
      ids << Fabricate(
        :post,
        cooked:
          "A post with optimized image <img src='/#{upload_path}/_optimized/601/961/defghijklmno.png'>",
      ).id
      Fabricate(:post)
      ids << Fabricate(
        :post,
        cooked: "A post with upload <img src='/#{upload_path}/original/1X/abc/defghijklmno.png'>",
      ).id
      ids << Fabricate(
        :post,
        cooked:
          "A post with upload link <a href='https://cdn.example.com/original/1X/abc/defghijklmno.png'>",
      ).id
      ids << Fabricate(
        :post,
        cooked:
          "A post with optimized image <img src='https://cdn.example.com/bucket/optimized/1X/abc/defghijklmno.png'>",
      ).id
      Fabricate(
        :post,
        cooked:
          "A post with external link <a href='https://example.com/wp-content/uploads/abcdef.gif'>",
      )
      ids << Fabricate(
        :post,
        cooked:
          'A post with missing upload <img src="https://cdn.example.com/images/transparent.png" data-orig-src="upload://defghijklmno.png">',
      ).id
      ids << Fabricate(
        :post,
        cooked:
          'A post with video upload <video width="100%" height="100%" controls=""><source src="https://cdn.example.com/uploads/short-url/XefghijklmU9.mp4"><a href="https://cdn.example.com/uploads/short-url/XefghijklmU9.mp4">https://cdn.example.com/uploads/short-url/XefghijklmU9.mp4</a></video>',
      ).id
      expect(Post.have_uploads.order(:id).pluck(:id)).to eq(ids)
    end
  end

  describe "#each_upload_url" do
    it "correctly identifies all upload urls" do
      SiteSetting.authorized_extensions = "*"
      upload1 = Fabricate(:upload)
      upload2 = Fabricate(:upload)
      upload3 = Fabricate(:video_upload)
      upload4 = Fabricate(:upload)
      upload5 = Fabricate(:upload)
      upload6 = Fabricate(:video_upload)
      upload7 = Fabricate(:upload, extension: "vtt")
      upload8 = Fabricate(:video_upload)

      set_cdn_url "https://awesome.com/somepath"

      post = Fabricate(:post, raw: <<~RAW)
      A post with image, video and link upload.

      ![](#{upload1.short_url})

      "#{GlobalSetting.cdn_url}#{upload4.url}"

      <a href='#{Discourse.base_url}#{upload2.url}'>Link to upload</a>
      ![](http://example.com/external.png)

      #{Discourse.base_url}#{upload3.short_path}

      <video poster="#{Discourse.base_url}#{upload5.url}">
        <source src="#{Discourse.base_url}#{upload6.url}" type="video/mp4" />
        <track src="#{Discourse.base_url}#{upload7.url}" label="English" kind="subtitles" srclang="en" default />
      </video>

      <div class="video-placeholder-container" data-video-src="#{Discourse.base_url}#{upload8.url}" dir="ltr" style="cursor: pointer;">
        <div class="video-placeholder-wrapper">
          <div class="video-placeholder-overlay">
            <svg class="fa d-icon d-icon-play svg-icon svg-string" xmlns="http://www.w3.org/2000/svg">
              <use href="#play"></use>
            </svg>
          </div>
        </div>
      </div>
      RAW

      urls = []
      paths = []

      post.each_upload_url do |src, path, _|
        urls << src
        paths << path
      end

      expect(urls).to contain_exactly(
        "#{GlobalSetting.cdn_url}#{upload1.url}",
        "#{GlobalSetting.cdn_url}#{upload4.url}",
        "#{Discourse.base_url}#{upload2.url}",
        "#{Discourse.base_url}#{upload3.short_path}",
        "#{Discourse.base_url}#{upload5.url}",
        "#{Discourse.base_url}#{upload6.url}",
        "#{Discourse.base_url}#{upload7.url}",
        "#{Discourse.base_url}#{upload8.url}",
      )

      expect(paths).to contain_exactly(
        upload1.url,
        upload4.url,
        upload2.url,
        nil,
        upload5.url,
        upload6.url,
        upload7.url,
        upload8.url,
      )
    end

    it "correctly identifies secure uploads" do
      setup_s3
      SiteSetting.authorized_extensions = "pdf|png|jpg|csv"
      SiteSetting.secure_uploads = true

      upload1 = Fabricate(:upload_s3, secure: true)
      upload2 = Fabricate(:upload_s3, secure: true)

      # Test including domain:
      upload1_url = UrlHelper.cook_url(upload1.url, secure: true)
      # Test without domain:
      upload2_path = URI.parse(UrlHelper.cook_url(upload2.url, secure: true)).path

      post = Fabricate(:post, raw: <<~RAW)
       <img src="#{upload1_url}"/>
       <img src="#{upload2_path}"/>
      RAW

      sha1s = []

      post.each_upload_url { |src, path, sha| sha1s << sha }

      expect(sha1s).to contain_exactly(upload1.sha1, upload2.sha1)
    end

    it "correctly identifies missing uploads with short url" do
      upload = Fabricate(:upload)
      url = upload.short_url
      sha1 = upload.sha1
      upload.destroy!

      post = Fabricate(:post, raw: "![upload](#{url})")

      urls = []
      paths = []
      sha1s = []

      post.each_upload_url do |src, path, sha|
        urls << src
        paths << path
        sha1s << sha
      end

      expect(urls).to contain_exactly(url)
      expect(paths).to contain_exactly(nil)
      expect(sha1s).to contain_exactly(sha1)
    end

    it "skips external URLs containing an upload URL in the query string" do
      setup_s3

      urls = []
      upload = Fabricate(:upload_s3)
      post =
        Fabricate(
          :post,
          raw:
            "<a href='https://link.example.com/redirect?url=#{Discourse.store.cdn_url(upload.url)}'>Link to upload</a>",
        )
      post.each_upload_url { |src, _, _| urls << src }
      expect(urls).to be_empty
    end

    it "skips short upload URLs hosted outside the configured host" do
      upload = Fabricate(:upload)

      raw = <<~RAW
      [Upload link with Discourse.base_url](#{Discourse.base_url}/uploads/short-url/#{upload.sha1}.#{upload.extension})
      [Upload link without Discourse.base_url](https://some.other.host/uploads/short-url/#{upload.sha1}.#{upload.extension})
      [Upload link without host](/uploads/short-url/#{upload.sha1}.#{upload.extension})
      RAW

      post = Fabricate(:post, raw: raw)
      urls = []
      post.each_upload_url { |src, _, _| urls << src }

      expect(urls).to contain_exactly(
        "#{Discourse.base_url}/uploads/short-url/#{upload.sha1}.#{upload.extension}",
        "/uploads/short-url/#{upload.sha1}.#{upload.extension}",
      )
    end

    it "skip S3 cdn urls with different path" do
      setup_s3
      SiteSetting.Upload.stubs(:s3_cdn_url).returns("https://cdn.example.com/site1")

      urls = []
      raw =
        "<img src='https://cdn.example.com/site1/original/1X/bc68acbc8c022726e69f980e00d6811212r.jpg' /><img src='https://cdn.example.com/site2/original/1X/bc68acbc8c022726e69f980e00d68112128.jpg' />"
      post = Fabricate(:post, raw: raw)
      post.each_upload_url { |src, _, _| urls << src }
      expect(urls).to contain_exactly(
        "https://cdn.example.com/site1/original/1X/bc68acbc8c022726e69f980e00d6811212r.jpg",
      )
    end
  end

  describe "#publish_change_to_clients! inside a transaction" do
    fab!(:post)

    let(:channel) { "/topic/#{post.topic_id}" }

    it "publishes post changes and stats to the audience of the committed category" do
      group = Fabricate(:group)
      category = Fabricate(:private_category, group:)

      messages =
        MessageBus.track_publish(channel) do
          Post.transaction(requires_new: true) do
            post.publish_change_to_clients!(:created)
            post.publish_change_to_clients!(:revised, reload_topic: true)
            Topic.find(post.topic_id).update!(category:)
          end
        end

      expect(messages).to contain_exactly(
        have_attributes(group_ids: [group.id], data: include(type: :created, id: post.id)),
        have_attributes(group_ids: [group.id], data: include(type: :stats, id: post.topic_id)),
        have_attributes(
          group_ids: [group.id],
          data: include(type: :revised, id: post.id, reload_topic: true),
        ),
      )
    end

    it "keeps each post's options when the caller reuses a hash" do
      reply = Fabricate(:post, topic: post.topic)
      options = { skip_topic_stats: true, reload_topic: false }

      messages =
        MessageBus.track_publish(channel) do
          Post.transaction(requires_new: true) do
            post.publish_change_to_clients!(:created, options)
            options[:reload_topic] = true
            reply.publish_change_to_clients!(:created, options)
          end
        end

      expect(messages.map(&:data)).to contain_exactly(
        include(type: :created, id: post.id, reload_topic: false),
        include(type: :created, id: reply.id, reload_topic: true),
      )
    end

    it "discards post changes and topic stats when the outer transaction rolls back" do
      messages =
        MessageBus.track_publish(channel) do
          Post.transaction(requires_new: true) do
            Post.transaction(requires_new: true) do
              post.publish_change_to_clients!(:created)
              post.publish_change_to_clients!(:revised)
            end
            raise ActiveRecord::Rollback
          end
        end

      expect(messages).to be_empty
    end

    it "skips creation but still publishes revisions for a post trashed before commit" do
      messages =
        MessageBus.track_publish(channel) do
          Post.transaction(requires_new: true) do
            post.publish_change_to_clients!(:created)
            post.update!(deleted_at: Time.current)
            post.publish_change_to_clients!(:revised)
          end
        end

      expect(messages.map(&:data)).to contain_exactly(include(type: :revised, id: post.id))
    end
  end

  describe "#publish_change_to_clients!" do
    fab!(:user1, :user)
    fab!(:user3, :user)
    fab!(:topic) { Fabricate(:private_message_topic, user: user1) }
    fab!(:post) { Fabricate(:post, topic: topic) }
    fab!(:group_user) { Fabricate(:group_user, user: user3) }
    fab!(:topic_allowed_group) do
      Fabricate(:topic_allowed_group, topic: topic, group: group_user.group)
    end
    let(:user2) { topic.allowed_users.last }

    it "sends the post and topic stats to all private message participants" do
      freeze_time(Time.utc(2026, 1, 2, 3, 4, 5, 123_000))
      participants = [user1.id, user2.id, user3.id]
      message = {
        id: post.id,
        post_number: post.post_number,
        updated_at: "2026-01-02T03:04:05.123Z",
        user_id: post.user_id,
        username: post.user.username,
        last_editor_id: post.last_editor_id,
        type: :created,
        version: post.version,
      }

      messages =
        MessageBus.track_publish("/topic/#{topic.id}") { post.publish_change_to_clients!(:created) }

      expect(messages).to contain_exactly(
        have_attributes(data: message, user_ids: match_array(participants)),
        have_attributes(data: include(type: :stats), user_ids: match_array(participants)),
      )
    end

    it "skips publishing topic stats when requested" do
      options = { skip_topic_stats: true }.freeze

      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          post.publish_change_to_clients!(:created, options)
        end

      expect(messages.map(&:data)).to contain_exactly(include(type: :created))
      expect(messages.first.data).not_to have_key(:skip_topic_stats)
    end

    it "includes moderators only when they can see the private message" do
      moderator = Fabricate(:moderator)
      original_subtype = topic.subtype
      expect(created_audience).not_to include(moderator.id)

      topic.update!(subtype: TopicSubtype.moderator_warning)
      expect(created_audience).to include(moderator.id)

      topic.update!(subtype: original_subtype)
      expect(created_audience).not_to include(moderator.id)

      PostActionCreator.create(user1, post, :off_topic)
      expect(created_audience).to include(moderator.id)
    end

    it "excludes staff who cannot see the private message from whisper audiences" do
      moderator = Fabricate(:moderator)
      admin = Fabricate(:admin)
      whisper = Fabricate(:whisper, topic: topic, user: admin)

      audience = created_audience(whisper)

      expect(audience).to include(admin.id)
      expect(audience).not_to include(moderator.id)
    end

    def created_audience(target = post)
      target.reload # the topic association memoizes attributes this audience depends on
      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          target.publish_change_to_clients!(:created)
        end

      messages.find { |message| message.data[:type] == :created }.user_ids
    end
  end

  describe "#cannot_permanently_delete_reason" do
    fab!(:post)
    fab!(:admin)

    before do
      freeze_time
      PostDestroyer.new(admin, post).destroy
    end

    it "returns error message if same admin and time did not pass" do
      expect(post.cannot_permanently_delete_reason(admin)).to eq(
        I18n.t(
          "post.cannot_permanently_delete.wait_or_different_admin",
          time_left: RateLimiter.time_left(Post::PERMANENT_DELETE_TIMER.to_i),
        ),
      )
    end

    it "returns nothing if different admin" do
      expect(post.cannot_permanently_delete_reason(Fabricate(:admin))).to eq(nil)
    end
  end

  describe "#canonical_url" do
    it "is able to determine correct canonical urls" do
      # ugly, but no interface to set this and we don't want to create
      # 100 posts to test this thing
      TopicView.stubs(:chunk_size).returns(2)

      post1 = Fabricate(:post)
      topic = post1.topic

      post2 = Fabricate(:post, topic: topic)
      post3 = Fabricate(:post, topic: topic)
      post4 = Fabricate(:post, topic: topic)

      topic_url = post1.topic.url

      expect(post1.canonical_url).to eq("#{topic_url}#post_#{post1.post_number}")
      expect(post2.canonical_url).to eq("#{topic_url}#post_#{post2.post_number}")

      expect(post3.canonical_url).to eq("#{topic_url}?page=2#post_#{post3.post_number}")
      expect(post4.canonical_url).to eq("#{topic_url}?page=2#post_#{post4.post_number}")
    end
  end

  describe "relative_url" do
    it "returns the correct post url with subfolder install" do
      set_subfolder "/forum"
      post = Fabricate(:post)

      expect(post.relative_url).to eq(
        "/forum/t/#{post.topic.slug}/#{post.topic.id}/#{post.post_number}",
      )
    end
  end

  describe "full_url" do
    it "returns the correct post url with subfolder install" do
      set_subfolder "/forum"
      post = Fabricate(:post)

      expect(post.full_url).to eq(
        "#{Discourse.base_url_no_prefix}/forum/t/#{post.topic.slug}/#{post.topic.id}/#{post.post_number}",
      )
    end
  end

  describe "public_posts_count_per_day" do
    before do
      freeze_time_safe

      Fabricate(:post)
      Fabricate(:post, created_at: 1.day.ago)
      Fabricate(:post, created_at: 1.day.ago)
      Fabricate(:post, created_at: 2.days.ago)
      Fabricate(:post, created_at: 4.days.ago)
    end

    let(:listable_topics_count_per_day) do
      { 1.day.ago.to_date => 2, 2.days.ago.to_date => 1, Time.now.utc.to_date => 1 }
    end

    it "collect closed interval public post count" do
      expect(Post.public_posts_count_per_day(2.days.ago, Time.now)).to include(
        listable_topics_count_per_day,
      )
      expect(Post.public_posts_count_per_day(2.days.ago, Time.now)).not_to include(
        4.days.ago.to_date => 1,
      )
    end

    it "returns the correct number of public posts per day when there are no public posts" do
      Fabricate(:whisper, created_at: 6.days.ago)
      Fabricate(:whisper, created_at: 7.days.ago)

      expect(Post.public_posts_count_per_day(10.days.ago, 5.days.ago)).to be_empty
    end

    it "returns the correct number of public posts per day with category filter" do
      category = Fabricate(:category)
      another_category = Fabricate(:category)

      topic = Fabricate(:topic, category: category)
      another_topic = Fabricate(:topic, category: another_category)

      Fabricate(:post, topic: topic, created_at: 6.days.ago)
      Fabricate(:post, topic: topic, created_at: 7.days.ago)
      Fabricate(:post, topic: another_topic, created_at: 6.days.ago)
      Fabricate(:post, topic: another_topic, created_at: 7.days.ago)

      expect(Post.public_posts_count_per_day(10.days.ago, 5.days.ago, category.id)).to eq(
        6.days.ago.to_date => 1,
        7.days.ago.to_date => 1,
      )

      expect(
        Post.public_posts_count_per_day(
          10.days.ago,
          5.days.ago,
          [category.id, another_category.id],
        ),
      ).to eq(6.days.ago.to_date => 2, 7.days.ago.to_date => 2)
    end

    it "returns the correct number of public posts per day with group filter" do
      user = Fabricate(:user)
      group_user = Fabricate(:user)
      group = Fabricate(:group)
      group.add(group_user)

      Fabricate(:post, user: user, created_at: 6.days.ago)
      Fabricate(:post, user: user, created_at: 7.days.ago)
      Fabricate(:post, user: group_user, created_at: 6.days.ago)
      Fabricate(:post, user: group_user, created_at: 7.days.ago)

      expect(
        Post.public_posts_count_per_day(10.days.ago, 5.days.ago, nil, false, [group.id]),
      ).to eq(6.days.ago.to_date => 1, 7.days.ago.to_date => 1)
    end
  end

  describe "#has_localization?" do
    it "returns true if the post has localization" do
      post = Fabricate(:post)
      Fabricate(:post_localization, post: post, locale: "zh_CN")

      expect(post.has_localization?(:zh_CN)).to eq(true)
      expect(post.has_localization?(:zh_CN)).to eq(true)
      expect(post.has_localization?("zh-CN")).to eq(true)

      expect(post.has_localization?("z")).to eq(false)
    end
  end

  describe "#get_localization" do
    it "returns the localization with the specified locale" do
      I18n.locale = "ja"
      post = Fabricate(:post)
      zh_localization = Fabricate(:post_localization, post: post, locale: "zh_CN")
      Fabricate(:post_localization, post: post, locale: "ja_JP")
      ja_localization = Fabricate(:post_localization, post: post, locale: "ja")

      expect(post.get_localization(:zh_CN)).to eq(zh_localization)
      expect(post.get_localization("zh-CN")).to eq(zh_localization)
      expect(post.get_localization("xx")).to eq(nil)
      expect(post.get_localization).to eq(ja_localization)
    end

    it "returns a regional localization (ja_JP) when the user's locale (ja) is not available" do
      I18n.locale = "ja"
      post = Fabricate(:post)
      ja_jp_localization = Fabricate(:post_localization, post: post, locale: "ja_JP")

      expect(post.get_localization).to eq(ja_jp_localization)
    end

    it "returns a normalized localization (pt) if the user's locale (pt_BR) is not available" do
      I18n.locale = "pt_BR"
      post = Fabricate(:post)
      pt_localization = Fabricate(:post_localization, post: post, locale: "pt")

      expect(post.get_localization).to eq(pt_localization)
    end
  end

  describe "#destroy_same_language_localizations" do
    it "destroys localizations sharing the post's base language" do
      post = Fabricate(:post, locale: "pt-BR")
      Fabricate(:post_localization, post:, locale: "pt")
      Fabricate(:post_localization, post:, locale: "pt_BR")
      es_localization = Fabricate(:post_localization, post:, locale: "es")

      post.destroy_same_language_localizations

      expect(post.localizations.reload).to contain_exactly(es_localization)
    end

    it "treats SQL wildcards in the post's locale literally" do
      post = Fabricate(:post, locale: "%")
      localization = Fabricate(:post_localization, post:, locale: "es")

      post.destroy_same_language_localizations

      expect(post.localizations.reload).to contain_exactly(localization)
    end
  end

  describe "#in_user_locale?" do
    it "returns true if the post has localization in the user's locale" do
      I18n.locale = "ja"
      post = Fabricate(:post, locale: "ja")

      expect(post.in_user_locale?).to eq(true)
      post.update!(locale: "ja_JP")
      expect(post.in_user_locale?).to eq(true)

      post.update!(locale: "es")
      expect(post.in_user_locale?).to eq(false)
    end
  end

  describe "#before_save" do
    it "replaces empty locales with nil" do
      post = Fabricate(:post, locale: "en")

      post.locale = ""
      post.save!

      expect(post.reload.locale).to eq(nil)
    end
  end

  describe "#reply_notification_target" do
    fab!(:op_user, :user)
    fab!(:topic) { Fabricate(:topic, user: op_user) }
    fab!(:first_post) { Fabricate(:post, topic: topic, user: op_user, post_number: 1) }

    it "returns the parent post's user when reply_to_post_number is set" do
      replier = Fabricate(:user)
      target_user = Fabricate(:user)
      target_post = Fabricate(:post, topic: topic, user: target_user, post_number: 2)
      reply = Fabricate(:post, topic: topic, user: replier, reply_to_post_number: 2)

      expect(reply.reply_notification_target).to eq(target_user)
    end

    it "returns nil for a root post in a flat topic" do
      replier = Fabricate(:user)
      root = Fabricate(:post, topic: topic, user: replier, reply_to_post_number: nil)

      expect(root.reply_notification_target).to be_nil
    end

    context "when the topic is in nested view" do
      before do
        SiteSetting.nested_replies_enabled = true
        Fabricate(:nested_topic, topic: topic)
      end

      it "redirects a root post to the topic's first-post author" do
        replier = Fabricate(:user)
        root = Fabricate(:post, topic: topic, user: replier, reply_to_post_number: nil)

        expect(root.reply_notification_target).to eq(op_user)
      end

      it "returns nil when the OP posts a root themselves" do
        root = Fabricate(:post, topic: topic, user: op_user, reply_to_post_number: nil)

        expect(root.reply_notification_target).to be_nil
      end

      it "still resolves to the parent author for a non-root reply" do
        replier = Fabricate(:user)
        target_user = Fabricate(:user)
        Fabricate(:post, topic: topic, user: target_user, post_number: 2)
        reply = Fabricate(:post, topic: topic, user: replier, reply_to_post_number: 2)

        expect(reply.reply_notification_target).to eq(target_user)
      end

      it "returns nil when the first post has been deleted" do
        first_post.trash!
        replier = Fabricate(:user)
        root = Fabricate(:post, topic: topic, user: replier, reply_to_post_number: nil)

        expect(root.reply_notification_target).to be_nil
      end
    end
  end

  describe "#valid?" do
    let(:post_class) do
      Class.new(Post) do
        attr_reader :callback_ran

        def self.name
          "Post"
        end

        validate { @callback_ran = true }
      end
    end

    it "halts before subsequent validate callbacks when raw exceeds max_post_length" do
      post =
        post_class.new(
          topic: Fabricate(:topic),
          user: Fabricate(:user),
          raw: "a" * (SiteSetting.max_post_length + 1),
        )

      expect(post.valid?).to eq(false)
      expect(post.callback_ran).to be_nil
      expect(post.errors[:raw].first).to include(
        "is limited to #{SiteSetting.max_post_length} characters",
      )
    end

    it "still runs subsequent validate callbacks for an exempt admin static doc post" do
      topic = Fabricate(:topic)
      admin = Fabricate(:admin)
      SiteSetting.guidelines_topic_id = topic.id
      post =
        post_class.new(
          topic: topic,
          user: admin,
          acting_user: admin,
          raw: "a" * (SiteSetting.max_post_length + 1),
        )

      expect(post.valid?).to eq(true)
      expect(post.callback_ran).to eq(true)
    end
  end
end
