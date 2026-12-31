# frozen_string_literal: true

RSpec.describe Chat::CreateThread do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of :channel_id }
    it { is_expected.to validate_presence_of :original_message_id }
    it { is_expected.to validate_length_of(:title).is_at_most(Chat::Thread::MAX_TITLE_LENGTH) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:current_user, :user)
    fab!(:another_user, :user)
    fab!(:channel_1) { Fabricate(:chat_channel, threading_enabled: true) }
    fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel_1) }
    fab!(:dm_channel) do
      Fabricate(
        :direct_message_channel,
        users: [current_user, another_user],
        threading_enabled: true,
      )
    end
    fab!(:dm_message) { Fabricate(:chat_message, chat_channel: dm_channel) }

    let(:guardian) { Guardian.new(current_user) }
    let(:title) { nil }
    let(:params) { { original_message_id: message_1.id, channel_id: channel_1.id, title: } }
    let(:dependencies) { { guardian: } }

    before do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:everyone]
    end

    context "when all steps pass" do
      it { is_expected.to run_successfully }

      it "creates a thread" do
        result
        expect(result.thread).to be_persisted
      end

      it "associates the original message to the thread" do
        expect {
          result
          message_1.reload
        }.to change { message_1.thread }.from(nil).to(result.thread)
      end

      it "publishes a `thread_created` MessageBus event for public channels" do
        message = MessageBus.track_publish("/chat/#{channel_1.id}") { result }.first
        expect(message.data["type"]).to eq("thread_created")
      end

      it "publishes a `thread_created` MessageBus event for DM channels" do
        params[:channel_id] = dm_channel.id
        params[:original_message_id] = dm_message.id
        params[:guardian] = Guardian.new(another_user)
        message = MessageBus.track_publish("/chat/#{dm_channel.id}") { result }.first

        expect(message.data["type"]).to eq("thread_created")
      end

      it "triggers a discourse event `chat_thread_created`" do
        event = DiscourseEvent.track_events(:chat_thread_created) { result }.first

        expect(event[:params][0]).to eq(result.thread)
      end

      it "sets the title when existing" do
        params[:title] = "Restaurant for Saturday"
        result
        expect(result.thread.title).to eq(params[:title])
      end

      context "when a thread is already present" do
        before do
          Chat::CreateThread.call(
            guardian: current_user.guardian,
            params: {
              original_message_id: message_1.id,
              channel_id: channel_1.id,
            },
          )
        end

        it "uses the existing thread" do
          expect { result }.not_to change { Chat::Thread.count }
        end
      end
    end

    context "when params are not valid" do
      before { params.delete(:original_message_id) }

      it { is_expected.to fail_a_contract }
    end

    context "when channel does not exist" do
      before { params[:channel_id] = 0 }

      it { is_expected.to fail_to_find_a_model(:channel) }
    end

    context "when user cannot see channel" do
      fab!(:private_channel_1) { Fabricate(:private_category_channel, group: Fabricate(:group)) }

      before { params[:channel_id] = private_channel_1.id }

      it { is_expected.to fail_a_policy(:can_view_channel) }
    end

    context "when user can only see a readonly category channel" do
      fab!(:group) { Fabricate(:group, users: [current_user]) }
      fab!(:category) do
        Fabricate(
          :private_category,
          group: group,
          permission_type: CategoryGroup.permission_types[:readonly],
        )
      end
      fab!(:channel_1) { Fabricate(:category_channel, chatable: category, threading_enabled: true) }
      fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel_1) }

      it { is_expected.to fail_a_policy(:can_create_thread_in_channel) }
    end

    context "when channel is not open" do
      context "when channel is read_only" do
        before { channel_1.update!(status: :read_only) }

        it { is_expected.to fail_a_policy(:can_create_thread_in_channel) }
      end

      context "when channel is closed" do
        before { channel_1.update!(status: :closed) }

        it { is_expected.to fail_a_policy(:can_create_thread_in_channel) }

        context "when user is staff" do
          let(:guardian) { Guardian.new(Fabricate(:admin)) }

          it { is_expected.to run_successfully }
        end
      end

      context "when channel is archived" do
        before { channel_1.update!(status: :archived) }

        it { is_expected.to fail_a_policy(:can_create_thread_in_channel) }
      end
    end

    context "when threading is not enabled for the channel" do
      before { channel_1.update!(threading_enabled: false) }

      it { is_expected.to fail_a_policy(:threading_enabled_for_channel) }
    end

    context "when the original message belongs to another channel" do
      fab!(:channel_2) { Fabricate(:chat_channel, threading_enabled: true) }

      before { params[:channel_id] = channel_2.id }

      it { is_expected.to fail_to_find_a_model(:original_message) }
    end

    context "when the original message has been destroyed" do
      before { message_1.destroy! }

      it { is_expected.to fail_to_find_a_model(:original_message) }
    end

    context "when the original message is a reply in a trashed thread" do
      fab!(:thread) { Fabricate(:chat_thread, channel: channel_1, original_message: message_1) }
      fab!(:reply) { Fabricate(:chat_message, chat_channel: channel_1, thread: thread) }

      before do
        message_1.trash!
        params[:original_message_id] = reply.id
      end

      it { is_expected.to fail_a_policy(:can_see_message_thread) }

      context "when user is a moderator" do
        let(:guardian) { Guardian.new(Fabricate(:admin)) }

        it "returns the existing thread" do
          expect(result).to be_a_success
          expect(result.thread).to eq(thread)
        end
      end
    end
  end
end
