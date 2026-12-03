# frozen_string_literal: true

RSpec.describe Chat::ReviewableMessage, type: :model do
  fab!(:moderator)
  fab!(:user)
  fab!(:chat_channel)
  fab!(:chat_message) { Fabricate(:chat_message, chat_channel: chat_channel, user: user) }
  fab!(:reviewable) do
    Fabricate(:chat_reviewable_message, target: chat_message, created_by: moderator)
  end

  it { is_expected.to validate_length_of(:type).is_at_most(100) }
  it { is_expected.to validate_length_of(:target_type).is_at_most(100) }

  it "agree_and_keep agrees with the flag and doesn't delete the message" do
    reviewable.perform(moderator, :agree_and_keep_message)

    expect(reviewable).to be_approved
    expect(chat_message.reload.deleted_at).not_to be_present
  end

  it "agree_and_keep_deleted agrees with the flag and keeps the message deleted" do
    chat_message.trash!(user)
    reviewable.perform(moderator, :agree_and_keep_deleted)
    expect(reviewable).to be_approved
    expect(chat_message.reload.deleted_at).to be_present
  end

  it "agree_and_delete agrees with the flag and deletes the message" do
    chat_message_id = chat_message.id
    reviewable.perform(moderator, :agree_and_delete)

    expect(reviewable).to be_approved
    expect(Chat::Message.with_deleted.find_by(id: chat_message_id).deleted_at).to be_present
  end

  it "agree_and_delete destroys the watched thread notifications of the thread the message started" do
    thread = Fabricate(:chat_thread, channel: chat_channel, original_message: chat_message)
    watcher = Fabricate(:user)
    thread.add(watcher, notification_level: :watching)
    notification =
      Fabricate(
        :notification,
        user: watcher,
        topic: nil,
        notification_type: Notification.types[:chat_watched_thread],
        data: { chat_thread_id: thread.id, description: chat_message.message }.to_json,
      )

    reviewable.perform(moderator, :agree_and_delete)

    expect(Notification.exists?(notification.id)).to eq(false)
  end

  it "agree_and_restore agrees with the flag and restores the message" do
    chat_message.trash!(user)
    reviewable.perform(moderator, :agree_and_restore)

    expect(reviewable).to be_approved
    expect(chat_message.reload.deleted_at).to be_nil
  end

  it "perform_disagree disagrees with the flag and does nothing" do
    reviewable.perform(moderator, :disagree)

    expect(reviewable).to be_rejected
  end

  it "perform_disagree_and_restore disagrees with the flag and restores the message" do
    chat_message.trash!(user)
    reviewable.perform(moderator, :disagree_and_restore)

    expect(reviewable).to be_rejected
    expect(chat_message.reload.deleted_at).to be_nil
  end

  it "perform_ignore ignores the flag and does nothing" do
    reviewable.perform(moderator, :ignore)

    expect(reviewable).to be_ignored
    expect(chat_message.reload.deleted_at).not_to be_present
  end

  context "when the flagged message author is silenced" do
    before do
      UserSilencer.silence(
        user,
        Discourse.system_user,
        silenced_till: 10.minutes.from_now,
        reason: I18n.t("chat.errors.auto_silence_from_flags"),
      )
    end

    it "perform_disagree unsilences the user" do
      reviewable.perform(moderator, :disagree)

      expect(user.reload.silenced?).to eq(false)
    end

    it "perform_disagree_and_restore unsilences the user" do
      chat_message.trash!(user)
      reviewable.perform(moderator, :disagree_and_restore)

      expect(user.reload.silenced?).to eq(false)
    end
  end
end
