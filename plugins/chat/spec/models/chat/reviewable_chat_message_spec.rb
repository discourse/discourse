# frozen_string_literal: true

RSpec.describe Chat::ReviewableMessage, type: :model do
  fab!(:moderator)
  fab!(:user)
  fab!(:chat_channel)
  fab!(:chat_message) { Fabricate(:chat_message, chat_channel: chat_channel, user: user) }
  fab!(:reviewable) do
    Fabricate(:chat_reviewable_message, target: chat_message, created_by: moderator)
  end

  before { SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone] }

  it { is_expected.to validate_length_of(:type).is_at_most(100) }
  it { is_expected.to validate_length_of(:target_type).is_at_most(100) }

  it "uses the channel title in reviewable note mention notifications" do
    SiteSetting.enable_mentions = true
    recipient = Fabricate(:admin)
    chat_channel.update!(name: "Reviewable mention testing")

    ReviewableNote.create!(
      reviewable: reviewable,
      user: moderator,
      content: "@#{recipient.username}",
    )

    notification =
      recipient.notifications.find_by!(notification_type: Notification.types[:mentioned])
    expect(notification.data_hash["topic_title"]).to eq(chat_channel.name)
    expect(notification.url).to eq("/review/#{reviewable.id}")
  end

  it "sends a removal notice without a link when the chat channel is already removed" do
    Jobs.run_immediately!

    chat_channel.trash!(moderator)

    expect(reviewable.reload.perform(moderator, :agree_and_delete)).to be_success

    notice = Topic.find_by!(title: "Flagged chat message removed by staff")
    cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
    expect(cooked.text).to include("your chat message was removed")
    expect(cooked.css("a").map(&:text)).not_to include("your chat message")
  end

  describe "#actions_for" do
    it "requires classification for restrictive chat actions" do
      reviewable.update!(target_created_by: user)

      actions = reviewable.actions_for(moderator.guardian).to_a

      expect(actions.select(&:dsa_classification_required).map(&:server_action)).to contain_exactly(
        "agree_and_delete",
        "delete_and_agree",
        "agree_and_suspend",
        "agree_and_silence",
      )
    end
  end

  describe "#perform" do
    it "sends a removal notice without a link when the author has disabled chat" do
      Jobs.run_immediately!
      user.user_option.update!(chat_enabled: false)

      expect(reviewable.perform(moderator, :agree_and_delete)).to be_success

      notice = Topic.find_by!(title: "Flagged chat message removed by staff")
      cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
      expect(cooked.text).to include("your chat message was removed")
      expect(cooked.css("a").map(&:text)).not_to include("your chat message")
    end

    it "sends a removal notice without a link when the author cannot access chat" do
      Jobs.run_immediately!
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:staff].to_s

      expect(reviewable.perform(moderator, :agree_and_delete)).to be_success

      notice = Topic.find_by!(title: "Flagged chat message removed by staff")
      cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
      expect(cooked.text).to include("your chat message was removed")
      expect(cooked.css("a").map(&:text)).not_to include("your chat message")
    end

    it "links to the channel timeline when staff remove a thread's original message" do
      Jobs.run_immediately!
      chat_channel.update!(threading_enabled: true)
      Fabricate(:chat_thread, channel: chat_channel, original_message: chat_message)

      expect(reviewable.reload.perform(moderator, :agree_and_delete)).to be_success

      notice = Topic.find_by!(title: "Flagged chat message removed by staff")
      cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
      link = cooked.css("a").find { |anchor| anchor.text == "your chat message" }
      expect(link&.[]("href")).to end_with("/chat/c/-/#{chat_channel.id}/#{chat_message.id}")
    end

    it "links to the channel when a removed reply's thread is unavailable" do
      Jobs.run_immediately!
      chat_channel.update!(threading_enabled: true)
      thread = Fabricate(:chat_thread, channel: chat_channel)
      chat_message.update!(thread:)
      thread.original_message.trash!(moderator)

      expect(reviewable.reload.perform(moderator, :agree_and_delete)).to be_success

      notice = Topic.find_by!(title: "Flagged chat message removed by staff")
      cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
      link = cooked.css("a").find { |anchor| anchor.text == "your chat message" }
      expect(link&.[]("href")).to end_with("/chat/c/-/#{chat_channel.id}")
    end

    it "suspends the author and deletes the flagged message" do
      reviewable.update!(target_created_by: user)

      result =
        reviewable.perform(
          moderator,
          :agree_and_suspend,
          reason: "spam",
          suspend_until: 2.days.from_now,
        )

      expect(result).to be_success
      expect(user.reload).to be_suspended
      expect(chat_message.reload.deleted_at).to be_present
      expect(reviewable.reload).to be_approved
    end

    it "keeps the content and reviewable unchanged when silence details are invalid" do
      reviewable.update!(target_created_by: user)

      result = reviewable.perform(moderator, :agree_and_silence, reason: "spam")

      expect(result).not_to be_success
      expect(user.reload).not_to be_silenced
      expect(chat_message.reload.deleted_at).to be_nil
      expect(reviewable.reload).to be_pending
    end

    context "when the dsa_reporting_enabled site setting is enabled" do
      before do
        reviewable.update!(target_created_by: chat_message.user)
        freeze_time
        enable_dsa_reporting
      end

      it "creates no statement when unsilence_user handles the chat message reviewable" do
        UserSilencer.silence(user, moderator, silenced_till: 2.days.from_now, reason: "Spam")

        expect {
          expect(reviewable.perform(moderator, :unsilence_user)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when agree_and_keep_message handles the chat message reviewable" do
        expect {
          expect(reviewable.perform(moderator, :agree_and_keep_message)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "classifies the removal and tells the author why the message was removed" do
        Jobs.run_immediately!

        SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
        SiteSetting.site_contact_group_name = Fabricate(:group).id.to_s
        upload = Fabricate(:upload)
        chat_message.update!(message: "First line\rSecond line", uploads: [upload])
        reviewable.add_score(moderator, ReviewableScore.types[:inappropriate])
        classification = {
          community_rule: {
            "ground" => "Be respectful",
            "explanation" => "Personal attacks are not allowed.",
          },
          category: "STATEMENT_CATEGORY_OTHER_VIOLATION_TC",
        }

        expect {
          expect(
            reviewable.perform(moderator, :agree_and_delete, dsa_classification: classification),
          ).to be_success
        }.to change { Topic.where(archetype: Archetype.private_message).count }.by(1)

        expect(chat_message.reload.deleted_at).to be_present
        expect(reviewable.reload).to be_approved
        statement = reviewable.dsa_statement_of_records.sole
        expect(statement).to be_ready
        expect(statement.classified_by_id).to eq(moderator.id)
        expect(statement.payload).to include("incompatible_content_ground" => "Be respectful")

        notice = Topic.find_by!(title: "Flagged chat message removed by staff")
        expect(notice.allowed_users).to include(user)
        expect(notice.allowed_groups).to be_empty
        cooked = Nokogiri::HTML5.fragment(notice.first_post.cooked)
        expect(cooked.at_css("pre code").text.chomp).to eq(
          "First line\nSecond line\n#{upload.original_filename}",
        )
        link = cooked.css("a").find { |anchor| anchor.text == "your chat message" }
        expect(link&.[]("href")).to end_with(chat_message.url)
        expect(cooked.text).to include(
          "Your chat message was flagged as inappropriate: the community feels it is offensive",
        )
        expect(cooked.at_css("details summary").text).to eq("Be respectful")
        expect(cooked.at_css('a[href="mailto:appeals@example.com"]')).to be_present
      end

      it "records a statement when agree_and_delete handles the chat message reviewable" do
        expect { reviewable.perform(moderator, :agree_and_delete) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged chat message was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => chat_message.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end

      it "records a statement when delete_and_agree handles the chat message reviewable" do
        expect { reviewable.perform(moderator, :delete_and_agree) }.to change(
          DsaStatementOfRecord,
          :count,
        ).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The flagged chat message was removed.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_TEXT"],
          "content_date" => chat_message.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_visibility" => ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        )
      end

      it "keeps deleted content deleted without DSA classification" do
        chat_message.trash!(moderator)

        actions = reviewable.actions_for(moderator.guardian).to_a
        keep_deleted = actions.find { |action| action.server_action == "agree_and_keep_deleted" }
        expect(keep_deleted.dsa_classification_required).to eq(false)

        expect {
          expect(reviewable.perform(moderator, :agree_and_keep_deleted)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when agree_and_restore handles the chat message reviewable" do
        chat_message.trash!(moderator)

        expect {
          expect(reviewable.perform(moderator, :agree_and_restore)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when disagree_and_restore handles the chat message reviewable" do
        chat_message.trash!(moderator)

        expect {
          expect(reviewable.perform(moderator, :disagree_and_restore)).to be_success
        }.not_to change(DsaStatementOfRecord, :count)
      end

      it "creates no statement when disagree handles the chat message reviewable" do
        expect { expect(reviewable.perform(moderator, :disagree)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "creates no statement when ignore handles the chat message reviewable" do
        expect { expect(reviewable.perform(moderator, :ignore)).to be_success }.not_to change(
          DsaStatementOfRecord,
          :count,
        )
      end

      it "records a statement when agree_and_suspend handles the chat message reviewable" do
        expect {
          reviewable.perform(
            moderator,
            :agree_and_suspend,
            reason: "Spam",
            suspend_until: 2.days.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" => "The author of the flagged chat message was suspended.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => chat_message.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_account" => "DECISION_ACCOUNT_SUSPENDED",
          "end_date_account_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end

      it "records a statement when agree_and_silence handles the chat message reviewable" do
        expect {
          reviewable.perform(
            moderator,
            :agree_and_silence,
            reason: "Spam",
            silenced_till: 2.days.from_now,
          )
        }.to change(DsaStatementOfRecord, :count).by(1)

        statement = DsaStatementOfRecord.find_by!(reviewable_id: reviewable.id)

        expect(statement).to be_pending
        expect(statement.payload).to eq(
          "territorial_scope" => DsaStatementOfRecord::TERRITORIAL_SCOPE,
          "decision_facts" =>
            "The author of the flagged chat message had their ability to participate restricted.",
          "source_type" => "SOURCE_VOLUNTARY",
          "decision_ground" => "DECISION_GROUND_INCOMPATIBLE_CONTENT",
          "automated_detection" => "No",
          "automated_decision" => "AUTOMATED_DECISION_NOT_AUTOMATED",
          "content_type" => ["CONTENT_TYPE_OTHER"],
          "content_type_other" => "User account",
          "content_date" => chat_message.user.created_at.to_date.iso8601,
          "application_date" => Date.current.iso8601,
          "decision_provision" => "DECISION_PROVISION_PARTIAL_SUSPENSION",
          "end_date_service_restriction" => 2.days.from_now.to_date.iso8601,
        )
      end
    end
  end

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

  context "when the flagged message author was silenced for this message" do
    before do
      UserSilencer.silence(
        user,
        Discourse.system_user,
        silenced_till: 10.minutes.from_now,
        reason: I18n.t("chat.errors.auto_silence_from_flags"),
        reviewable_id: reviewable.id,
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

    it "attributes the unsilence to the moderator and the reviewable" do
      reviewable.perform(moderator, :disagree)

      history =
        UserHistory.find_by(action: UserHistory.actions[:unsilence_user], target_user_id: user.id)

      expect(history.acting_user_id).to eq(moderator.id)
      expect(history.reviewable_id).to eq(reviewable.id)
    end
  end

  context "when the flagged message author was silenced for something else" do
    before do
      UserSilencer.silence(
        user,
        Discourse.system_user,
        silenced_till: 10.minutes.from_now,
        reason: "unrelated reason",
      )
    end

    it "perform_disagree leaves the user silenced" do
      reviewable.perform(moderator, :disagree)

      expect(user.reload.silenced?).to eq(true)
    end
  end

  context "when a silence from this flag was already lifted and a new one replaced it" do
    before do
      UserSilencer.silence(
        user,
        Discourse.system_user,
        silenced_till: 10.minutes.from_now,
        reason: I18n.t("chat.errors.auto_silence_from_flags"),
        reviewable_id: reviewable.id,
      )
      UserSilencer.unsilence(user, moderator)

      UserSilencer.silence(
        user,
        Discourse.system_user,
        silenced_till: 10.minutes.from_now,
        reason: "unrelated reason",
      )
    end

    it "perform_disagree leaves the later, unrelated silence in place" do
      reviewable.perform(moderator, :disagree)

      expect(user.reload.silenced?).to eq(true)
    end
  end

  describe "#perform_unsilence_user" do
    def unsilence_action(guardian = moderator.guardian)
      reviewable.actions_for(guardian).to_a.find { |a| a.server_action == "unsilence_user" }
    end

    it "is not offered when the author is not silenced" do
      expect(unsilence_action).to eq(nil)
    end

    context "when the author is silenced" do
      before do
        UserSilencer.silence(
          user,
          Discourse.system_user,
          silenced_till: 10.minutes.from_now,
          reason: I18n.t("chat.errors.auto_silence_from_flags"),
        )
      end

      it "is offered with a translated label" do
        action = unsilence_action

        expect(action).to be_present
        expect(I18n.t(action.label)).to eq("Unsilence author")
        expect(I18n.t(action.completed_message)).to eq("Author unsilenced.")
      end

      it "is set apart from the actions that resolve the flag" do
        secondary_bundles = reviewable.actions_for(moderator.guardian).bundles.select(&:secondary)

        expect(secondary_bundles.flat_map(&:actions).map(&:server_action)).to eq(["unsilence_user"])
      end

      it "is not offered to a user who cannot unsilence the author" do
        expect(unsilence_action(Fabricate(:user).guardian)).to eq(nil)
      end

      it "lifts the silence without resolving the flag" do
        reviewable.perform(moderator, :unsilence_user)

        expect(user.reload.silenced?).to eq(false)
        expect(reviewable.reload).to be_pending
      end

      it "attributes the unsilence to the moderator and the reviewable" do
        reviewable.perform(moderator, :unsilence_user)

        history =
          UserHistory.find_by(action: UserHistory.actions[:unsilence_user], target_user_id: user.id)

        expect(history.acting_user_id).to eq(moderator.id)
        expect(history.reviewable_id).to eq(reviewable.id)
      end
    end
  end

  describe "serialization when a flagged reply's thread original is trashed" do
    fab!(:channel) { Fabricate(:category_channel, threading_enabled: true) }
    fab!(:original) { Fabricate(:chat_message, chat_channel: channel) }
    fab!(:thread) { Fabricate(:chat_thread, channel:, original_message: original) }
    fab!(:reply) { Fabricate(:chat_message, chat_channel: channel, thread:, message: "Flagged") }
    fab!(:reviewable) do
      Fabricate(
        :chat_reviewable_message,
        target: reply,
        target_created_by: reply.user,
        payload: {
          message_cooked: reply.cooked,
        },
      )
    end

    it "keeps target_id and cooked for live replies in trashed threads and clears them when the reply is trashed" do
      original.trash!
      reviewable.reload

      serialized =
        Chat::ReviewableMessageSerializer.new(
          reviewable,
          scope: moderator.guardian,
          root: false,
        ).as_json
      expect(serialized[:target_id]).to eq(reply.id)
      expect(serialized[:cooked]).to eq(reply.cooked)

      reply.trash!

      serialized_trashed =
        Chat::ReviewableMessageSerializer.new(
          Chat::ReviewableMessage.find(reviewable.id),
          scope: moderator.guardian,
          root: false,
        ).as_json
      expect(serialized_trashed[:target_id]).to be_nil
      expect(serialized_trashed[:cooked]).to be_nil
    end
  end
end
