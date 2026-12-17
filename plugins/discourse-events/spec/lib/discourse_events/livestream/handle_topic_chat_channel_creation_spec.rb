# frozen_string_literal: true

RSpec.describe DiscourseEvents::Livestream do
  describe ".handle_topic_chat_channel_creation" do
    let(:topic) { Fabricate(:topic) }

    context "when the topic has no category" do
      it "does not create a chat channel" do
        described_class.handle_topic_chat_channel_creation(topic)

        expect(Chat::Channel.count).to eq(0)
      end
    end

    context "when the topic has a category" do
      let(:category) { Fabricate(:category) }

      before { topic.update!(category: category) }

      context "when the first post is not a livestream event" do
        before do
          SiteSetting.discourse_events_enabled = true
          post = Fabricate(:post, topic: topic)
          Fabricate(:event, post: post, livestream: false)
        end

        it "does not create a chat channel" do
          described_class.handle_topic_chat_channel_creation(topic)

          expect(Chat::Channel.count).to eq(0)
        end
      end

      context "when the first post is a livestream event" do
        before do
          SiteSetting.discourse_events_enabled = true
          post = Fabricate(:post, topic: topic)
          Fabricate(
            :event,
            post: post,
            livestream: true,
            location: "https://www.youtube.com/live/abc123",
          )
        end

        it "creates a chat channel" do
          described_class.handle_topic_chat_channel_creation(topic)

          expect(Chat::Channel.count).to eq(1)
          expect(Chat::Channel.first.chatable).to eq(category)
          expect(Chat::Channel.first.emoji).to eq("spiral_calendar")
        end

        it "creates a topic chat channel" do
          described_class.handle_topic_chat_channel_creation(topic)

          expect(DiscourseEvents::Livestream::TopicChatChannel.count).to eq(1)
          expect(DiscourseEvents::Livestream::TopicChatChannel.first.topic).to eq(topic)
        end

        it "creates a user chat channel membership for the topic creator" do
          described_class.handle_topic_chat_channel_creation(topic)

          expect(Chat::UserChatChannelMembership.where(user: topic.user, following: false)).to exist
        end

        it "deletes the chat channel and the topic chat channel when the topic is destroyed" do
          described_class.handle_topic_chat_channel_creation(topic)

          expect(Chat::Channel.count).to eq(1)

          topic.destroy!

          expect(Chat::Channel.count).to eq(0)
          expect(DiscourseEvents::Livestream::TopicChatChannel.count).to eq(0)
        end

        it "deletes the topic chat channel when the chat channel is destroyed" do
          described_class.handle_topic_chat_channel_creation(topic)

          expect(DiscourseEvents::Livestream::TopicChatChannel.count).to eq(1)

          Chat::Channel.first.destroy!

          expect(DiscourseEvents::Livestream::TopicChatChannel.count).to eq(0)
        end

        it "deletes the topic chat channel when the chat channel is soft deleted" do
          described_class.handle_topic_chat_channel_creation(topic)
          expect(DiscourseEvents::Livestream::TopicChatChannel.count).to eq(1)
          expect(Chat::Channel.count).to eq(1)

          chat_channel = Chat::Channel.first
          Chat::TrashChannel.call(
            guardian: Guardian.new(Fabricate(:admin)),
            params: {
              channel_id: chat_channel.id,
            },
          )
          expect(chat_channel.reload).to be_trashed
          expect(DiscourseEvents::Livestream::TopicChatChannel.count).to eq(0)
        end

        it "deletes the chat channel when topic chat channel is destroyed" do
          described_class.handle_topic_chat_channel_creation(topic)

          expect(DiscourseEvents::Livestream::TopicChatChannel.count).to eq(1)

          DiscourseEvents::Livestream::TopicChatChannel.first.destroy!

          expect(Chat::Channel.count).to eq(0)
        end

        it "posts a pinned message referencing the topic" do
          described_class.handle_topic_chat_channel_creation(topic)

          channel = Chat::Channel.first
          message = Chat::Message.find_by(chat_channel: channel, user: Discourse.system_user)
          expect(message.message).to include(topic.title)
          expect(message.message).to include(topic.relative_url)
          expect(Chat::PinnedMessage.where(chat_message: message, chat_channel: channel)).to exist
          expect(DiscourseEvents::Livestream::TopicChatChannel.first.reference_message_id).to eq(
            message.id,
          )
        end

        it "escapes markdown metacharacters from the topic title in the reference message" do
          malicious =
            Fabricate(:topic, category: category, title: "Party](https://evil.example) oops")
          malicious_post = Fabricate(:post, topic: malicious)
          Fabricate(
            :event,
            post: malicious_post,
            livestream: true,
            location: "https://www.youtube.com/live/abc123",
          )

          channel = malicious.reload.topic_chat_channel.chat_channel
          message = Chat::Message.find_by(chat_channel: channel, user: Discourse.system_user)
          expect(message.message).to include("Party\\](https://evil.example) oops")
          expect(message.message).not_to include("[Party](")

          links = Nokogiri::HTML5.fragment(message.cooked).css("a")

          expect(links.size).to eq(1)
          expect([malicious.relative_url, malicious.url]).to include(links.first["href"])
          expect(links.first.text).to eq(malicious.title)
        end

        it "updated the chat channel when the topic category is updated" do
          described_class.handle_topic_chat_channel_creation(topic)

          expect(Chat::Channel.first.chatable).to eq(category)

          new_category = Fabricate(:category)

          topic.update!(category: new_category)

          expect(Chat::Channel.first.chatable).to eq(new_category)
        end
      end
    end
  end
end
