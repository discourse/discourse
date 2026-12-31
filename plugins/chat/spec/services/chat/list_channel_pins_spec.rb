# frozen_string_literal: true

RSpec.describe Chat::ListChannelPins do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:channel_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:chatters, :group)
    fab!(:user) { Fabricate(:user, group_ids: [chatters.id]) }
    fab!(:channel, :chat_channel)
    fab!(:membership) do
      Fabricate(:user_chat_channel_membership, chat_channel: channel, user: user)
    end
    fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel) }
    fab!(:message_2) { Fabricate(:chat_message, chat_channel: channel) }
    fab!(:pin_1) { Fabricate(:chat_pinned_message, chat_channel: channel, chat_message: message_1) }
    fab!(:pin_2) { Fabricate(:chat_pinned_message, chat_channel: channel, chat_message: message_2) }

    let(:guardian) { Guardian.new(user) }
    let(:params) { { channel_id: channel.id } }
    let(:dependencies) { { guardian: } }

    before { SiteSetting.chat_allowed_groups = chatters }

    context "when params are not valid" do
      let(:params) { {} }

      it { is_expected.to fail_a_contract }
    end

    context "when channel is not found" do
      let(:params) { { channel_id: -1 } }

      it { is_expected.to fail_to_find_a_model(:channel) }
    end

    context "when user cannot access channel" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }

      before { channel.update!(chatable: private_category) }

      it { is_expected.to fail_a_policy(:can_view_channel) }
    end

    context "when anonymous public channel access is allowed" do
      let(:guardian) { Guardian.new(nil) }

      before do
        SiteSetting.chat_allowed_groups =
          "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
      end

      it { is_expected.to run_successfully }

      it "returns pinned messages" do
        expect(result[:pins]).to contain_exactly(pin_1, pin_2)
      end
    end

    context "when all conditions are met" do
      it { is_expected.to run_successfully }

      it "returns pinned messages" do
        expect(result[:pins]).to contain_exactly(pin_1, pin_2)
      end

      it "orders pins by timeline (oldest message first)" do
        expect(result[:pins].map(&:chat_message_id)).to eq([message_1.id, message_2.id])
      end

      it "returns membership" do
        expect(result[:membership]).to eq(membership)
      end

      context "when user has no membership" do
        before { membership.destroy! }

        it { is_expected.to run_successfully }

        it "returns pinned messages" do
          expect(result[:pins]).to contain_exactly(pin_1, pin_2)
        end

        it "returns nil membership" do
          expect(result[:membership]).to be_nil
        end
      end

      context "when a pinned reply belongs to a trashed thread" do
        fab!(:original_message) { Fabricate(:chat_message, chat_channel: channel) }
        fab!(:thread) do
          Fabricate(:chat_thread, channel: channel, original_message: original_message)
        end
        fab!(:reply) { Fabricate(:chat_message, chat_channel: channel, thread: thread) }
        fab!(:reply_pin) do
          Fabricate(:chat_pinned_message, chat_channel: channel, chat_message: reply)
        end

        before do
          channel.update!(threading_enabled: true)
          original_message.trash!
        end

        it "excludes the pinned reply for regular users" do
          expect(result[:pins]).to contain_exactly(pin_1, pin_2)
        end

        it "includes the pinned reply with its message loaded for moderators" do
          admin = Fabricate(:admin)
          mod_result = described_class.call(params:, guardian: Guardian.new(admin))

          expect(mod_result[:pins]).to contain_exactly(pin_1, pin_2, reply_pin)
          expect(mod_result[:pins].find { |pin| pin.id == reply_pin.id }.chat_message).to eq(reply)
        end
      end
    end
  end
end
