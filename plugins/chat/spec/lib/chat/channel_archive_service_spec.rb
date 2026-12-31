# frozen_string_literal: true

describe Chat::ChannelArchiveService do
  class FakeArchiveError < StandardError
  end

  fab!(:channel, :category_channel)
  fab!(:user) { Fabricate(:admin, refresh_auto_groups: true) }
  fab!(:category)

  let(:topic_params) { { topic_title: "This will be a new topic", category_id: category.id } }

  before { SiteSetting.chat_enabled = true }

  describe "#create_archive_process" do
    fab!(:channel_messages) { Fabricate.times(3, :chat_message, chat_channel: channel) }

    it "marks the channel as read_only" do
      described_class.create_archive_process(
        chat_channel: channel,
        acting_user: user,
        topic_params: topic_params,
      )
      expect(channel.reload.status).to eq("read_only")
    end

    it "creates the chat channel archive record to save progress and topic params" do
      described_class.create_archive_process(
        chat_channel: channel,
        acting_user: user,
        topic_params: topic_params,
      )
      channel_archive = Chat::ChannelArchive.find_by(chat_channel: channel)
      expect(channel_archive.archived_by).to eq(user)
      expect(channel_archive.destination_topic_title).to eq("This will be a new topic")
      expect(channel_archive.destination_category_id).to eq(category.id)
      expect(channel_archive.total_messages).to eq(3)
      expect(channel_archive.archived_messages).to eq(0)
    end

    it "enqueues the archive job" do
      channel_archive =
        described_class.create_archive_process(
          chat_channel: channel,
          acting_user: user,
          topic_params: topic_params,
        )
      expect(
        job_enqueued?(
          job: Jobs::Chat::ChannelArchive,
          args: {
            chat_channel_archive_id: channel_archive.id,
          },
        ),
      ).to eq(true)
    end

    it "does nothing if there is already an archive record for the channel" do
      described_class.create_archive_process(
        chat_channel: channel,
        acting_user: user,
        topic_params: topic_params,
      )
      expect {
        described_class.create_archive_process(
          chat_channel: channel,
          acting_user: user,
          topic_params: topic_params,
        )
      }.not_to change { Chat::ChannelArchive.count }
    end

    it "does not count already deleted messages toward the archive total" do
      new_message = Fabricate(:chat_message, chat_channel: channel)
      new_message.trash!
      channel_archive =
        described_class.create_archive_process(
          chat_channel: channel,
          acting_user: user,
          topic_params: topic_params,
        )
      expect(channel_archive.total_messages).to eq(3)
    end
  end

  describe "#execute" do
    def create_messages(count)
      Fabricate.times(count, :chat_message, chat_channel: channel)
    end

    def create_threaded_messages(count, title: nil)
      original_message = Fabricate(:chat_message, chat_channel: channel)
      thread = Fabricate(:chat_thread, channel:, title:, original_message:)
      Fabricate.times(count - 1, :chat_message, chat_channel: channel, thread:)
      thread.update!(replies_count: count - 1)
    end

    let(:channel_archive) do
      described_class.create_archive_process(
        chat_channel: channel,
        acting_user: user,
        topic_params: topic_params,
      )
    end

    context "when archiving to a new topic" do
      let(:topic_params) do
        { topic_title: "This will be a new topic", category_id: category.id, tags: %w[news gossip] }
      end

      it "makes a topic, deletes all the messages, creates posts for batches of messages, and changes the channel to archived" do
        create_messages(9)
        channel_archive
        reaction_message = Chat::Message.last
        Chat::MessageReaction.create!(
          chat_message: reaction_message,
          user: Fabricate(:user, refresh_auto_groups: true),
          emoji: "+1",
        )
        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 3) do
          described_class.new(channel_archive).execute
        end

        channel_archive.reload
        expect(channel_archive.destination_topic.title).to eq("This will be a new topic")
        expect(channel_archive.destination_topic.category).to eq(category)
        expect(channel_archive.destination_topic.user).to eq(Discourse.system_user)
        expect(channel_archive.destination_topic.tags.map(&:name)).to match_array(%w[news gossip])

        topic = channel_archive.destination_topic
        expect(topic.posts.count).to eq(4)
        topic
          .posts
          .where.not(post_number: 1)
          .each do |post|
            expect(post.raw).to include("[chat")
            expect(post.raw).to include("noLink=\"true\"")
            expect(post.user).to eq(Discourse.system_user)

            if post.raw.include?(";#{reaction_message.id};")
              expect(post.raw).to include("reactions=")
            end
          end
        expect(topic.archived).to eq(true)

        expect(channel_archive.archived_messages).to eq(9)
        expect(channel_archive.chat_channel.status).to eq("archived")
        expect(channel_archive.chat_channel.chat_messages.count).to eq(0)
      end

      it "creates the correct posts for a channel with messages and threads" do
        channel.update!(threading_enabled: true)

        create_messages(2)
        create_threaded_messages(6, title: "a new thread")
        create_messages(7)
        create_threaded_messages(3)
        create_threaded_messages(27, title: "another long thread")
        create_messages(10)

        channel_archive

        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 5) do
          described_class.new(channel_archive).execute
        end

        channel_archive.reload
        topic = channel_archive.destination_topic
        expect(topic.posts.count).to eq(14)

        topic
          .posts
          .where.not(post_number: 1)
          .each do |post|
            case post.post_number
            when 2
              expect(post.raw).to include("a new thread")
              expect(post.raw).to include(
                I18n.t("chat.transcript.split_thread_range", start: 1, end: 2, total: 5),
              )
            when 3
              expect(post.raw).to include("a new thread")
              expect(post.raw).to include(
                I18n.t("chat.transcript.split_thread_range", start: 3, end: 5, total: 5),
              )
            when 5
              expect(post.raw).to include(
                "threadTitle=\"#{I18n.t("chat.transcript.default_thread_title")}\"",
              )
            when 10
              expect(post.raw).to include("another long thread")
              expect(post.raw).to include(
                I18n.t("chat.transcript.split_thread_range", start: 17, end: 20, total: 26),
              )
            end

            expect(post.raw).to include("[chat")
            expect(post.raw).to include("noLink=\"true\"")
            expect(post.user).to eq(Discourse.system_user)
          end
        expect(topic.archived).to eq(true)

        expect(channel_archive.archived_messages).to eq(55)
        expect(channel_archive.chat_channel.status).to eq("archived")
        expect(channel_archive.chat_channel.chat_messages.count).to eq(0)
      end

      it "destroys the watched thread notifications of the archived threads" do
        thread = Fabricate(:chat_thread, channel:)
        watcher = Fabricate(:user)
        thread.add(watcher, notification_level: :watching)
        notification =
          Fabricate(
            :notification,
            user: watcher,
            topic: nil,
            notification_type: Notification.types[:chat_watched_thread],
            data: {
              chat_thread_id: thread.id,
              description: thread.original_message.message,
            }.to_json,
          )
        channel_archive

        described_class.new(channel_archive).execute

        expect(Notification.exists?(notification.id)).to eq(false)
      end

      it "keeps a message that closes its quote inside the quote" do
        Fabricate(:chat_message, chat_channel: channel, message: "hi\n[/chat]\n\n**outside**")
        channel_archive
        described_class.new(channel_archive).execute

        cooked = channel_archive.reload.destination_topic.posts.last.cooked
        strong = Nokogiri::HTML5.fragment(cooked).at_css("strong")
        expect(strong.ancestors(".chat-transcript")).to be_present
      end

      it "does not stop the process if the post length is too high (validations disabled)" do
        create_messages(3)
        channel_archive
        SiteSetting.max_post_length = 1
        described_class.new(channel_archive).execute
        expect(channel_archive.reload.complete?).to eq(true)
      end

      it "successfully links uploads from messages to the post" do
        create_messages(3)
        channel_archive
        UploadReference.create!(target: Chat::Message.last, upload: Fabricate(:upload))
        described_class.new(channel_archive).execute
        expect(channel_archive.reload.complete?).to eq(true)
        expect(channel_archive.destination_topic.posts.last.upload_references.count).to eq(1)
      end

      it "successfully sends a private message to the archiving user" do
        create_messages(3)
        channel_archive
        described_class.new(channel_archive).execute
        expect(channel_archive.reload.complete?).to eq(true)
        pm_topic = Topic.private_messages.last
        expect(pm_topic.topic_allowed_users.first.user).to eq(channel_archive.archived_by)
        expect(pm_topic.title).to eq(
          I18n.t("system_messages.chat_channel_archive_complete.subject_template"),
        )
      end

      it "does not continue archiving if the destination topic fails to be created" do
        SiteSetting.max_emojis_in_title = 1

        create_messages(3)
        channel_archive
        channel_archive.update!(destination_topic_title: "Wow this is the new title :tada: :joy:")
        Discourse.expects(:warn_exception).once
        described_class.new(channel_archive).execute
        expect(channel_archive.reload.complete?).to eq(false)
        expect(channel_archive.reload.failed?).to eq(true)
        expect(channel_archive.archive_error).to eq("Title can't have more than 1 emoji")

        pm_topic = Topic.private_messages.last
        expect(pm_topic.title).to eq(
          I18n.t("system_messages.chat_channel_archive_failed.subject_template"),
        )
        expect(pm_topic.first_post.raw).to include("Title can't have more than 1 emoji")
      end

      it "uses the channel slug to autolink a hashtag for the channel in the PM" do
        create_messages(3)
        channel_archive
        described_class.new(channel_archive).execute
        expect(channel_archive.reload.complete?).to eq(true)
        pm_topic = Topic.private_messages.last
        expect(pm_topic.first_post.cooked).to have_tag(
          "a",
          with: {
            class: "hashtag-cooked",
            href: channel.relative_url,
            "data-type": "channel",
            "data-slug": channel.slug,
            "data-id": channel.id,
            "data-ref": "#{channel.slug}::channel",
          },
        ) do
          with_tag("span", with: { class: "hashtag-icon-placeholder" })
          with_tag("span", text: channel.title(user))
        end
      end

      it "keeps restricted categories, hidden tags, and private channels raw when archiving to a public topic" do
        SiteSetting.tagging_enabled = true
        restricted_group = Fabricate(:group)
        private_category = Fabricate(:private_category, group: restricted_group)
        private_channel =
          Fabricate(:category_channel, chatable: private_category, slug: "team-chat")
        hidden_tag = Fabricate(:tag, name: "internal-tag")
        Fabricate(:tag_group, permissions: { "staff" => 1 }, tags: [hidden_tag])

        Fabricate(
          :chat_message,
          chat_channel: channel,
          message:
            "Archive ##{category.slug} ##{private_category.slug} ##{hidden_tag.name} ##{private_channel.slug}",
        )
        channel_archive
        described_class.new(channel_archive).execute

        cooked = channel_archive.reload.destination_topic.posts.last.cooked
        expect(cooked).to include(category.name)
        expect(cooked).not_to include(
          private_category.name,
          %(data-slug="#{hidden_tag.name}"),
          private_channel.name,
        )
      end

      describe "channel members" do
        before do
          create_messages(3)
          channel
            .chat_messages
            .map(&:user)
            .each do |user|
              Chat::UserChatChannelMembership.create!(
                chat_channel: channel,
                user: user,
                following: true,
              )
            end
        end

        it "unfollows (leaves) the channel for all users" do
          expect(
            Chat::UserChatChannelMembership.where(chat_channel: channel, following: true).count,
          ).to eq(3)
          channel_archive
          described_class.new(channel_archive).execute
          expect(channel_archive.reload.complete?).to eq(true)
          expect(
            Chat::UserChatChannelMembership.where(chat_channel: channel, following: true).count,
          ).to eq(0)
        end

        it "resets unread state for all users" do
          Chat::UserChatChannelMembership.last.update!(
            last_read_message_id: channel.chat_messages.first.id,
          )
          channel_archive
          described_class.new(channel_archive).execute
          expect(channel_archive.reload.complete?).to eq(true)
          expect(Chat::UserChatChannelMembership.last.last_read_message_id).to eq(
            channel.chat_messages.last.id,
          )
        end
      end

      describe "chat_archive_destination_topic_status setting" do
        context "when set to archived" do
          before { SiteSetting.chat_archive_destination_topic_status = "archived" }

          it "archives the topic" do
            create_messages(3)
            channel_archive
            described_class.new(channel_archive).execute
            topic = channel_archive.destination_topic
            topic.reload
            expect(topic.archived).to eq(true)
          end
        end

        context "when set to open" do
          before { SiteSetting.chat_archive_destination_topic_status = "open" }

          it "leaves the topic open" do
            create_messages(3)
            channel_archive
            described_class.new(channel_archive).execute
            topic = channel_archive.destination_topic
            topic.reload
            expect(topic.archived).to eq(false)
            expect(topic.open?).to eq(true)
          end
        end

        context "when set to closed" do
          before { SiteSetting.chat_archive_destination_topic_status = "closed" }

          it "closes the topic" do
            create_messages(3)
            channel_archive
            described_class.new(channel_archive).execute
            topic = channel_archive.destination_topic
            topic.reload
            expect(topic.archived).to eq(false)
            expect(topic.closed?).to eq(true)
          end
        end

        context "when archiving to an existing topic" do
          it "does not change the status of the topic" do
            create_messages(3)
            channel_archive
            channel_archive.update(
              destination_topic_title: nil,
              destination_topic_id: Fabricate(:topic).id,
            )
            described_class.new(channel_archive).execute
            topic = channel_archive.destination_topic
            topic.reload
            expect(topic.archived).to eq(false)
            expect(topic.closed?).to eq(false)
          end
        end
      end
    end

    context "when archiving to an existing topic" do
      fab!(:topic)
      fab!(:existing_topic_posts) { Fabricate.times(3, :post, topic:) }

      let(:topic_params) { { topic_id: topic.id } }

      it "deletes all the messages, creates posts for batches of messages, and changes the channel to archived" do
        create_messages(9)
        channel_archive
        reaction_message = Chat::Message.last
        Chat::MessageReaction.create!(
          chat_message: reaction_message,
          user: Fabricate(:user),
          emoji: "+1",
        )
        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 3) do
          described_class.new(channel_archive).execute
        end

        channel_archive.reload
        expect(channel_archive.destination_topic.title).to eq(topic.title)
        expect(channel_archive.destination_topic.category).to eq(topic.category)
        expect(channel_archive.destination_topic.user).to eq(topic.user)

        topic = channel_archive.destination_topic

        # existing posts + 3 archive posts
        expect(topic.posts.count).to eq(6)
        topic
          .posts
          .where.not(post_number: [1, 2, 3])
          .each do |post|
            expect(post.raw).to include("[chat")
            expect(post.raw).to include("noLink=\"true\"")
            expect(post.user).to eq(Discourse.system_user)

            if post.raw.include?(";#{reaction_message.id};")
              expect(post.raw).to include("reactions=")
            end
          end
        expect(topic.archived).to eq(false)

        expect(channel_archive.archived_messages).to eq(9)
        expect(channel_archive.chat_channel.status).to eq("archived")
        expect(channel_archive.chat_channel.chat_messages.count).to eq(0)
      end

      it "handles errors gracefully, sends a private message to the archiving user, and is idempotent on retry" do
        create_messages(9)
        channel_archive

        Chat::ChannelArchiveService
          .any_instance
          .stubs(:create_post)
          .raises(FakeArchiveError.new("this is a test error"))

        Discourse.expects(:warn_exception).once
        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 3) do
          expect { described_class.new(channel_archive).execute }.to raise_error(FakeArchiveError)
        end

        expect(channel_archive.reload.archive_error).to eq("this is a test error")

        pm_topic = Topic.private_messages.last
        expect(pm_topic.topic_allowed_users.first.user).to eq(channel_archive.archived_by)
        expect(pm_topic.title).to eq(
          I18n.t("system_messages.chat_channel_archive_failed.subject_template"),
        )

        Chat::ChannelArchiveService.any_instance.unstub(:create_post)
        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 3) do
          described_class.new(channel_archive).execute
        end

        channel_archive.reload
        expect(channel_archive.archive_error).to eq(nil)
        expect(channel_archive.archived_messages).to eq(9)
        expect(channel_archive.complete?).to eq(true)
        # existing posts + 3 archive posts
        expect(topic.posts.count).to eq(6)
      end
    end

    context "with deleted threads and split thread retries" do
      it "excludes replies of trashed threads while publishing visible messages in the same batch" do
        channel.update!(threading_enabled: true)
        visible_message = Fabricate(:chat_message, chat_channel: channel, message: "visible msg")
        original = Fabricate(:chat_message, chat_channel: channel, message: "trashed starter")
        thread = Fabricate(:chat_thread, channel:, original_message: original)
        hidden_reply =
          Fabricate(:chat_message, chat_channel: channel, thread:, message: "hidden reply")
        original.trash!

        channel_archive
        described_class.new(channel_archive).execute

        channel_archive.reload
        posts_raw = channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw)
        expect(posts_raw.size).to eq(1)
        expect(posts_raw.first).to include(visible_message.message)
        expect(posts_raw.first).not_to include(hidden_reply.message)
        expect(channel_archive.archived_messages).to eq(1)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "excludes replies of purged thread originals" do
        channel.update!(threading_enabled: true)
        original = Fabricate(:chat_message, chat_channel: channel, message: "purged starter")
        thread = Fabricate(:chat_thread, channel:, original_message: original)
        hidden_reply =
          Fabricate(:chat_message, chat_channel: channel, thread:, message: "purged reply")
        original.destroy!

        channel_archive
        Jobs::Chat::ChannelArchive.new.execute(chat_channel_archive_id: channel_archive.id)

        channel_archive.reload
        expect(channel_archive.destination_topic.posts.count).to eq(1)
        expect(channel_archive.archived_messages).to eq(0)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
        expect(Chat::Message.with_deleted.find(hidden_reply.id)).to be_trashed
      end

      it "archives inline replies in a threading disabled channel but excludes forced deleted threads" do
        channel.update!(threading_enabled: false)
        inline_original = Fabricate(:chat_message, chat_channel: channel)
        inline_thread = Fabricate(:chat_thread, channel:, original_message: inline_original)
        inline_reply =
          Fabricate(
            :chat_message,
            chat_channel: channel,
            thread: inline_thread,
            message: "inline reply visible",
          )
        inline_original.trash!

        forced_original = Fabricate(:chat_message, chat_channel: channel)
        forced_thread =
          Fabricate(:chat_thread, channel:, original_message: forced_original, force: true)
        forced_reply =
          Fabricate(
            :chat_message,
            chat_channel: channel,
            thread: forced_thread,
            message: "forced reply hidden",
          )
        forced_original.trash!

        channel_archive
        described_class.new(channel_archive).execute

        channel_archive.reload
        posts_raw = channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw)
        expect(posts_raw.join("\n")).to include(inline_reply.message)
        expect(posts_raw.join("\n")).not_to include(forced_reply.message)
        expect(channel_archive.archived_messages).to eq(1)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "preserves visible replies across a split thread failure and retry without double counting" do
        channel.update!(threading_enabled: true)
        original = Fabricate(:chat_message, chat_channel: channel, message: "split starter")
        thread =
          Fabricate(:chat_thread, channel:, title: "split thread", original_message: original)
        replies =
          8.times.map do |i|
            Fabricate(:chat_message, chat_channel: channel, thread:, message: "split reply #{i}")
          end
        thread.update!(replies_count: replies.size)

        channel_archive
        service = described_class.new(channel_archive)
        call_count = 0
        original_create_post = service.method(:create_post)
        service.define_singleton_method(:create_post) do |*args, &block|
          call_count += 1
          raise FakeArchiveError.new("failed mid thread") if call_count == 3
          original_create_post.call(*args, &block)
        end

        Discourse.expects(:warn_exception).once
        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 5) do
          expect { service.execute }.to raise_error(FakeArchiveError)
        end

        expect(original.reload).not_to be_trashed
        expect(channel_archive.reload.complete?).to eq(false)
        expect(channel_archive.archived_messages).to eq(4)

        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 5) do
          described_class.new(channel_archive).execute
        end

        channel_archive.reload
        combined_raw =
          channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw).join("\n")
        expect(combined_raw).to include(original.message)
        replies.each { |reply| expect(combined_raw).to include(reply.message) }
        expect(channel_archive.archived_messages).to eq(9)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "stops publishing remaining split thread replies if moderation trashes the original mid archive" do
        channel.update!(threading_enabled: true)
        original = Fabricate(:chat_message, chat_channel: channel, message: "moderated starter")
        thread = Fabricate(:chat_thread, channel:, original_message: original)
        replies =
          8.times.map do |i|
            Fabricate(
              :chat_message,
              chat_channel: channel,
              thread:,
              message: "moderated reply #{i}",
            )
          end
        thread.update!(replies_count: replies.size)

        channel_archive
        service = described_class.new(channel_archive)
        actor = user
        call_count = 0
        original_create_post = service.method(:create_post)
        service.define_singleton_method(:create_post) do |*args, &block|
          call_count += 1
          original.trash!(actor) if call_count == 3
          original_create_post.call(*args, &block)
        end

        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 5) { service.execute }

        channel_archive.reload
        archive_posts = channel_archive.destination_topic.posts.where.not(post_number: 1)
        expect(archive_posts.count).to eq(1)
        expect(archive_posts.first.raw).to include("moderated reply 0", "moderated reply 3")
        expect(archive_posts.first.raw).not_to include("moderated reply 4", "moderated reply 7")
        expect(channel_archive.archived_messages).to eq(4)
        expect(channel_archive.total_messages).to eq(4)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "publishes replies that become visible before hidden message cleanup" do
        channel.update!(threading_enabled: true)
        visible_message = Fabricate(:chat_message, chat_channel: channel, message: "visible msg")
        original = Fabricate(:chat_message, chat_channel: channel, message: "trashed starter")
        thread = Fabricate(:chat_thread, channel:, original_message: original)
        reply =
          Fabricate(:chat_message, chat_channel: channel, thread:, message: "newly visible reply")
        original.trash!

        channel_archive
        service = described_class.new(channel_archive)
        target_channel = channel
        toggled = false
        original_delete_hidden = service.method(:delete_hidden_messages)
        service.define_singleton_method(:delete_hidden_messages) do
          if !toggled
            toggled = true
            target_channel.update!(threading_enabled: false)
          end
          original_delete_hidden.call
        end

        service.execute

        channel_archive.reload
        combined_raw =
          channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw).join("\n")
        expect(combined_raw).to include(visible_message.message)
        expect(combined_raw).to include(reply.message)
        expect(channel_archive.archived_messages).to eq(2)
        expect(channel_archive.total_messages).to eq(2)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "skips creating an empty continuation post when remaining split replies are trashed mid archive" do
        channel.update!(threading_enabled: true)
        original = Fabricate(:chat_message, chat_channel: channel, message: "split starter")
        thread =
          Fabricate(:chat_thread, channel:, title: "split thread", original_message: original)
        replies =
          8.times.map do |i|
            Fabricate(:chat_message, chat_channel: channel, thread:, message: "split reply #{i}")
          end
        thread.update!(replies_count: replies.size)

        channel_archive
        service = described_class.new(channel_archive)
        actor = user
        call_count = 0
        original_create_post = service.method(:create_post)
        service.define_singleton_method(:create_post) do |*args, &block|
          call_count += 1
          replies[4..7].each { |reply| reply.trash!(actor) } if call_count == 3
          original_create_post.call(*args, &block)
        end

        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 5) { service.execute }

        channel_archive.reload
        archive_posts = channel_archive.destination_topic.posts.where.not(post_number: 1)
        expect(archive_posts.count).to eq(1)
        expect(channel_archive.archived_messages).to eq(5)
        expect(channel_archive.total_messages).to eq(5)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "publishes a boundary deferred original even if its reply is trashed before the next post" do
        channel.update!(threading_enabled: true)
        ordinary =
          4.times.map do |i|
            Fabricate(:chat_message, chat_channel: channel, message: "ordinary #{i}")
          end
        original = Fabricate(:chat_message, chat_channel: channel, message: "boundary starter")
        thread = Fabricate(:chat_thread, channel:, original_message: original)
        reply = Fabricate(:chat_message, chat_channel: channel, thread:, message: "boundary reply")
        thread.update!(replies_count: 1)

        channel_archive
        service = described_class.new(channel_archive)
        actor = user
        call_count = 0
        original_create_post = service.method(:create_post)
        service.define_singleton_method(:create_post) do |*args, &block|
          call_count += 1
          reply.trash!(actor) if call_count == 3
          original_create_post.call(*args, &block)
        end

        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 5) { service.execute }

        channel_archive.reload
        combined_raw =
          channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw).join("\n")
        ordinary.each { |msg| expect(combined_raw).to include(msg.message) }
        expect(combined_raw).to include(original.message)
        expect(combined_raw).not_to include(reply.message)
        expect(channel_archive.archived_messages).to eq(5)
        expect(channel_archive.total_messages).to eq(5)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "publishes an original restored between selection and publication instead of deleting it" do
        channel.update!(threading_enabled: false)
        original = Fabricate(:chat_message, chat_channel: channel, message: "restored starter")
        thread = Fabricate(:chat_thread, channel:, original_message: original)
        reply = Fabricate(:chat_message, chat_channel: channel, thread:, message: "inline reply")
        original.trash!

        channel_archive
        service = described_class.new(channel_archive)
        restored = false
        original_create_post = service.method(:create_post)
        service.define_singleton_method(:create_post) do |*args, &block|
          if !restored && args.empty?
            restored = true
            original.recover!
          end
          original_create_post.call(*args, &block)
        end

        service.execute

        channel_archive.reload
        combined_raw =
          channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw).join("\n")
        expect(combined_raw).to include(reply.message)
        expect(combined_raw).to include(original.message)
        expect(channel_archive.archived_messages).to eq(2)
        expect(channel_archive.total_messages).to eq(2)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "omits orphan continuation context in a mixed batch when remaining split replies are trashed" do
        channel.update!(threading_enabled: true)
        original = Fabricate(:chat_message, chat_channel: channel, message: "mixed split starter")
        thread = Fabricate(:chat_thread, channel:, title: "mixed split", original_message: original)
        replies =
          6.times.map do |i|
            Fabricate(:chat_message, chat_channel: channel, thread:, message: "mixed reply #{i}")
          end
        thread.update!(replies_count: replies.size)
        after_message =
          Fabricate(:chat_message, chat_channel: channel, message: "unrelated after message")

        channel_archive
        service = described_class.new(channel_archive)
        actor = user
        call_count = 0
        original_create_post = service.method(:create_post)
        service.define_singleton_method(:create_post) do |*args, &block|
          call_count += 1
          replies[4..5].each { |reply| reply.trash!(actor) } if call_count == 3
          original_create_post.call(*args, &block)
        end

        stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 5) { service.execute }

        channel_archive.reload
        archive_posts =
          channel_archive.destination_topic.posts.where.not(post_number: 1).order(:post_number)
        expect(archive_posts.count).to eq(2)
        expect(archive_posts.second.raw).to include(after_message.message)
        expect(archive_posts.second.raw).not_to include(original.message)
        expect(channel_archive.archived_messages).to eq(6)
        expect(channel_archive.total_messages).to eq(6)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end

      it "archives thread replies even when the thread replies_count is stale" do
        channel.update!(threading_enabled: true)
        original = Fabricate(:chat_message, chat_channel: channel, message: "stale count starter")
        thread = Fabricate(:chat_thread, channel:, title: "stale count", original_message: original)
        reply =
          Fabricate(:chat_message, chat_channel: channel, thread:, message: "stale count reply")
        thread.update_column(:replies_count, 0)

        channel_archive
        described_class.new(channel_archive).execute

        channel_archive.reload
        combined_raw =
          channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw).join("\n")
        expect(combined_raw).to include(original.message)
        expect(combined_raw).to include(reply.message)
        expect(channel_archive.archived_messages).to eq(2)
        expect(channel_archive.complete?).to eq(true)
      end

      it "does not delete messages when the destination topic is trashed before a continuation post" do
        channel.update!(threading_enabled: true)
        original = Fabricate(:chat_message, chat_channel: channel, message: "topic gone starter")
        thread = Fabricate(:chat_thread, channel:, title: "topic gone", original_message: original)
        replies =
          6.times.map do |i|
            Fabricate(
              :chat_message,
              chat_channel: channel,
              thread:,
              message: "topic gone reply #{i}",
            )
          end
        thread.update!(replies_count: replies.size)

        channel_archive
        service = described_class.new(channel_archive)
        actor = user
        call_count = 0
        original_create_post = service.method(:create_post)
        service.define_singleton_method(:create_post) do |*args, &block|
          call_count += 1
          chat_channel_archive.destination_topic.trash!(actor) if call_count == 3
          original_create_post.call(*args, &block)
        end

        expect do
          stub_const(Chat::ChannelArchiveService, "ARCHIVED_MESSAGES_PER_POST", 5) do
            service.execute
          end
        end.to raise_error(ActiveRecord::RecordNotSaved)

        channel_archive.reload
        expect(channel_archive.complete?).to eq(false)
        expect(channel_archive.archive_error).to be_present
        expect(channel.chat_messages.pluck(:id)).to include(
          original.id,
          replies[4].id,
          replies[5].id,
        )
      end

      it "locks the channel and rechecks visibility when threading is enabled before batch locking" do
        channel.update!(threading_enabled: false)
        original = Fabricate(:chat_message, chat_channel: channel, message: "threading toggle om")
        thread = Fabricate(:chat_thread, channel:, original_message: original)
        reply =
          Fabricate(:chat_message, chat_channel: channel, thread:, message: "hidden after toggle")
        original.trash!(user)

        channel_archive
        service = described_class.new(channel_archive)
        actor = user
        channel_id = channel.id
        toggled = false
        original_lock_batch = service.method(:lock_batch_messages)
        service.define_singleton_method(:lock_batch_messages) do |messages|
          if !toggled
            toggled = true
            Chat::UpdateChannel.call(
              guardian: actor.guardian,
              params: {
                channel_id: channel_id,
                threading_enabled: true,
              },
            )
          end
          original_lock_batch.call(messages)
        end

        channel_locks = []
        callback =
          lambda do |*, payload|
            if payload[:sql]&.include?('FROM "chat_channels"') &&
                 payload[:sql].include?("FOR UPDATE")
              channel_locks << payload[:sql]
            end
          end

        ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { service.execute }

        channel_archive.reload
        expect(toggled).to eq(true)
        expect(channel_locks).not_to be_empty
        combined_raw =
          channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw).join("\n")
        expect(combined_raw).not_to include(reply.message)
        expect(channel_archive.archived_messages).to eq(0)
        expect(channel_archive.complete?).to eq(true)
        expect(reply.reload.trashed?).to eq(true)
      end

      it "archives replies that become visible when threading is disabled before hidden cleanup locking" do
        channel.update!(threading_enabled: true)
        original = Fabricate(:chat_message, chat_channel: channel, message: "threading disable om")
        thread = Fabricate(:chat_thread, channel:, original_message: original)
        reply =
          Fabricate(:chat_message, chat_channel: channel, thread:, message: "visible after toggle")
        original.trash!(user)

        channel_archive
        service = described_class.new(channel_archive)
        actor = user
        channel_id = channel.id
        toggled = false
        original_lock_batch = service.method(:lock_batch_messages)
        service.define_singleton_method(:lock_batch_messages) do |messages|
          if !toggled
            toggled = true
            Chat::UpdateChannel.call(
              guardian: actor.guardian,
              params: {
                channel_id: channel_id,
                threading_enabled: false,
              },
            )
          end
          original_lock_batch.call(messages)
        end

        service.execute

        channel_archive.reload
        expect(toggled).to eq(true)
        combined_raw =
          channel_archive.destination_topic.posts.where.not(post_number: 1).pluck(:raw).join("\n")
        expect(combined_raw).to include(reply.message)
        expect(channel_archive.archived_messages).to eq(1)
        expect(channel_archive.complete?).to eq(true)
        expect(channel.chat_messages.with_deleted_threads.count).to eq(0)
      end
    end
  end
end
