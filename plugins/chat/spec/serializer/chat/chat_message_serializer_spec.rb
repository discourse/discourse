# frozen_string_literal: true

describe Chat::MessageSerializer do
  subject(:serializer) { described_class.new(message_1, scope: guardian, root: nil) }

  fab!(:chat_channel, :category_channel)
  fab!(:message_poster, :user)
  fab!(:message_1) { Fabricate(:chat_message, user: message_poster, chat_channel: chat_channel) }
  fab!(:guardian_user) { Fabricate(:user, refresh_auto_groups: true) }

  let(:guardian) { Guardian.new(guardian_user) }

  describe "#mentioned_users with a configured mention limit" do
    it "is limited by max_mentions_per_chat_message setting" do
      Fabricate.times(2, :user_chat_mention, chat_message: message_1)
      SiteSetting.max_mentions_per_chat_message = 1

      expect(serializer.as_json[:mentioned_users].length).to eq(1)
    end
  end

  describe "#blocks" do
    it "serializes confirmation cards and scopes hashtags to the destination channel audience" do
      private_category = Fabricate(:private_category, group: Group[:staff])
      staff_channel = Fabricate(:category_channel, chatable: private_category)
      staff_message =
        Fabricate(
          :chat_message,
          chat_channel: staff_channel,
          user: Fabricate(:admin),
          blocks: [
            {
              type: "confirmation",
              title: "Editing category: ##{private_category.slug_ref}::category",
              description_label: "Duration:",
              question: "Change ##{private_category.slug_ref}::category?",
              parameters: [{ label: "name", value: "<new name>" }],
              elements: [{ type: "button", text: { type: "plain_text", text: "Yes" } }],
            },
          ],
        )

      card = described_class.new(staff_message, scope: guardian, root: nil).as_json[:blocks].first

      title = Nokogiri::HTML5.fragment(card[:cooked_title])
      expect(title.at_css("a.hashtag-cooked")["data-id"]).to eq(private_category.id.to_s)
      expect(card[:description_label]).to eq("Duration:")
      expect(card[:parameters]).to eq([{ "label" => "name", "value" => "<new name>" }])
      question = Nokogiri::HTML5.fragment(card[:cooked_question])
      expect(question.at_css("a.hashtag-cooked")["data-id"]).to eq(private_category.id.to_s)

      staff_message.blocks.first["status"] = "Approved by @#{staff_message.user.username}."
      staff_message.blocks.first["elements"] = []
      staff_message.save!
      resolved =
        Chat::MessageSerializer.new(staff_message, scope: guardian, root: false).as_json[
          :blocks
        ].first

      expect(resolved[:elements]).to be_empty
      status = Nokogiri::HTML5.fragment(resolved[:cooked_status])
      expect(status.at_css("a.mention").text).to eq("@#{staff_message.user.username}")

      message_1.update!(
        user: staff_message.user,
        blocks: [
          {
            type: "confirmation",
            title: "Editing category: ##{private_category.slug_ref}::category",
            question: "Change ##{private_category.slug_ref}::category?",
            parameters: [],
            elements: [],
          },
        ],
      )
      public_card = serializer.as_json[:blocks].first

      expect(
        Nokogiri::HTML5.fragment(public_card[:cooked_title]).at_css("a.hashtag-cooked"),
      ).to be_nil
      expect(
        Nokogiri::HTML5.fragment(public_card[:cooked_question]).at_css("a.hashtag-cooked"),
      ).to be_nil
    end

    it "serializes button presentation without its private value" do
      message_1.update!(
        blocks: [
          {
            type: "actions",
            elements: [
              {
                type: "button",
                text: {
                  type: "plain_text",
                  text: "Continue",
                },
                style: "success",
                icon: "check",
                value: "private-value",
              },
            ],
          },
        ],
      )

      serialized_button = serializer.as_json.dig(:blocks, 0, :elements, 0)

      expect(serialized_button).to eq(
        action_id: message_1.blocks.dig(0, "elements", 0, "action_id"),
        type: "button",
        text: {
          text: "Continue",
          type: "plain_text",
        },
        style: "success",
        icon: "check",
      )
    end
  end

  describe "#reactions" do
    fab!(:custom_emoji) { CustomEmoji.create!(name: "trout", upload: Fabricate(:upload)) }
    fab!(:reaction_1) do
      Fabricate(:chat_message_reaction, chat_message: message_1, emoji: custom_emoji.name)
    end

    context "when an emoji used in a reaction has been destroyed" do
      it "doesn’t return the reaction" do
        Emoji.clear_cache

        trout_reaction = serializer.as_json[:reactions].find { |r| r[:emoji] == "trout" }
        expect(trout_reaction).to be_present

        custom_emoji.destroy!
        Emoji.clear_cache

        trout_reaction = serializer.as_json[:reactions].find { |r| r[:emoji] == "trout" }
        expect(trout_reaction).to_not be_present
      end
    end
  end

  describe "#excerpt" do
    it "censors words" do
      watched_word = Fabricate(:watched_word, action: WatchedWord.actions[:censor])
      message = Fabricate(:chat_message, use_service: true, message: "ok #{watched_word.word}")
      serializer = described_class.new(message, scope: guardian, root: nil)

      expect(serializer.as_json[:excerpt]).to eq("ok ■■■■■")
    end

    it "escapes persisted upload filenames" do
      upload = Fabricate(:upload, original_filename: "<svg onload=alert(1)>.png")
      message = Fabricate(:chat_message, message: "", cooked: "", uploads: [upload])
      message.update!(excerpt: upload.original_filename)
      serializer = described_class.new(message, scope: guardian, root: nil)

      expect(serializer.as_json[:excerpt]).to eq("&lt;svg onload=alert(1)&gt;.png")
    end
  end

  describe "#is_action" do
    it "identifies action slash commands" do
      message_1.update!(message: "/me waves")
      expect(serializer.as_json[:is_action]).to eq(true)

      message_1.update!(message: "/shrug")
      expect(serializer.as_json[:is_action]).to eq(false)
    end
  end

  describe "#user" do
    context "when user has been destroyed" do
      it "returns a placeholder user" do
        message_1.user.destroy!
        message_1.reload

        expect(serializer.as_json[:user][:username]).to eq(I18n.t("chat.deleted_chat_username"))
      end
    end

    context "with user status" do
      it "adds status to user if status is enabled" do
        message_1.user.set_status!("test", "heart")
        SiteSetting.enable_user_status = true
        json = serializer.as_json
        expect(json[:user][:status]).to be_present
      end

      it "does not add status to user if status is disabled" do
        SiteSetting.enable_user_status = false
        json = serializer.as_json
        expect(json[:user][:status]).to be_nil
      end
    end
  end

  describe "#deleted_at" do
    context "when user has been destroyed" do
      it "has a deleted at date" do
        message_1.user.destroy!
        message_1.reload

        expect(serializer.as_json[:deleted_at]).to(be_within(1.second).of(Time.zone.now))
      end

      it "is marked as deleted by system user" do
        message_1.user.destroy!
        message_1.reload

        expect(serializer.as_json[:deleted_by_id]).to eq(Discourse.system_user.id)
      end
    end
  end

  describe "#available_flags" do
    context "when flagging on a regular channel" do
      let(:options) { { scope: guardian, root: nil, chat_channel: message_1.chat_channel } }

      it "omits the illegal flag when DSA reporting is enabled" do
        enable_dsa_reporting

        expect(serializer.as_json[:available_flags]).to contain_exactly(
          *PostActionType.flag_types.keys.reject { |name| name == :illegal },
        )
      end

      it "returns an empty list if the user already flagged the message" do
        reviewable = Fabricate(:chat_reviewable_message, target: message_1)

        serialized =
          described_class.new(
            message_1,
            options.merge(
              reviewable_ids: {
                message_1.id => reviewable.id,
              },
              user_flag_statuses: {
                message_1.id => ReviewableScore.statuses[:pending],
              },
            ),
          ).as_json

        expect(serialized[:available_flags]).to be_empty
      end

      it "return available flags if staff already reviewed the previous flag" do
        reviewable = Fabricate(:chat_reviewable_message, target: message_1)

        serialized =
          described_class.new(
            message_1,
            options.merge(
              reviewable_ids: {
                message_1.id => reviewable.id,
              },
              user_flag_statuses: {
                message_1.id => ReviewableScore.statuses[:ignored],
              },
            ),
          ).as_json

        expect(serialized[:available_flags]).to be_present
      end

      it "doesn't include notify_user for self-flags" do
        guardian_1 = Guardian.new(message_1.user)

        serialized =
          described_class.new(message_1, options.merge(scope: Guardian.new(message_poster))).as_json

        expect(serialized[:available_flags]).not_to include(:notify_user)
      end

      it "doesn't include the notify_user flag for bot messages" do
        message_1.update!(user: Discourse.system_user)

        serialized = described_class.new(message_1, options).as_json

        expect(serialized[:available_flags]).not_to include(:notify_user)
      end

      it "returns an empty list for anons" do
        serialized = described_class.new(message_1, options.merge(scope: Guardian.new)).as_json

        expect(serialized[:available_flags]).to be_empty
      end

      it "returns an empty list for silenced users" do
        guardian.user.update!(silenced_till: 1.month.from_now)

        serialized = described_class.new(message_1, options).as_json

        expect(serialized[:available_flags]).to be_empty
      end

      context "when allow_all_users_to_flag_illegal_content is enabled" do
        before do
          SiteSetting.email_address_to_report_illegal_content = "illegal@example.com"
          SiteSetting.allow_all_users_to_flag_illegal_content = true
        end

        it "returns only the illegal flag for silenced users" do
          guardian.user.update!(silenced_till: 1.month.from_now)

          serialized = described_class.new(message_1, options).as_json

          expect(serialized[:available_flags]).to contain_exactly(:illegal)
        end

        it "returns only the illegal flag for users outside the allowed groups" do
          SiteSetting.chat_message_flag_allowed_groups = ""

          serialized = described_class.new(message_1, options).as_json

          expect(serialized[:available_flags]).to contain_exactly(:illegal)
        end
      end

      it "returns an empty list if the message was deleted" do
        message_1.trash!

        serialized = described_class.new(message_1, options).as_json

        expect(serialized[:available_flags]).to be_empty
      end

      it "doesn't include notify_user if they are not in a PM allowed group" do
        SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_4]

        serialized = described_class.new(message_1, options).as_json

        expect(serialized[:available_flags]).not_to include(:notify_user)
      end

      it "returns an empty list if the user needs a higher TL to flag" do
        guardian.user.change_trust_level!(TrustLevel[2])
        SiteSetting.chat_message_flag_allowed_groups = Group::AUTO_GROUPS[:trust_level_3]

        serialized = described_class.new(message_1, options).as_json

        expect(serialized[:available_flags]).to be_empty
      end
    end

    context "when flagging DMs" do
      fab!(:dm_channel) do
        Fabricate(:direct_message_channel, users: [guardian_user, message_poster])
      end
      fab!(:dm_message) { Fabricate(:chat_message, user: message_poster, chat_channel: dm_channel) }

      let(:options) { { scope: guardian, root: nil, chat_channel: dm_channel } }

      it "doesn't include the notify_user flag type" do
        serialized = described_class.new(dm_message, options).as_json

        expect(serialized[:available_flags]).not_to include(:notify_user)
      end

      it "doesn't include the notify_moderators flag type" do
        serialized = described_class.new(dm_message, options).as_json

        expect(serialized[:available_flags]).not_to include(:notify_moderators)
      end

      it "includes other flags" do
        serialized = described_class.new(dm_message, options).as_json

        expect(serialized[:available_flags]).to include(:spam)
      end

      it "fallbacks to the object association when the chat_channel option is nil" do
        serialized = described_class.new(dm_message, options.except(:chat_channel)).as_json

        expect(serialized[:available_flags]).not_to include(:notify_moderators)
      end
    end
  end

  describe "#mentioned_users after a mentioned user is deleted" do
    it "doesn't fail if mentioned user was deleted" do
      mentioned_user = Fabricate(:user)
      message =
        Fabricate(
          :chat_message,
          message:
            "here should be a mention, but since we're fabricating objects it doesn't matter",
        )
      Fabricate(:user_chat_mention, chat_message: message, user: mentioned_user)

      mentioned_user.destroy!
      message.reload
      serializer = described_class.new(message, scope: guardian, root: nil)

      expect { serializer.as_json }.not_to raise_error
      expect(serializer.as_json[:mentioned_users]).to be_empty
    end

    context "with user status" do
      fab!(:user_status)
      fab!(:mentioned_user) { Fabricate(:user, user_status: user_status) }
      fab!(:message) do
        Fabricate(
          :chat_message,
          message:
            "there should be a mention here, but since we're fabricating objects it doesn't matter",
        )
      end
      fab!(:chat_mention) do
        Fabricate(:user_chat_mention, chat_message: message, user: mentioned_user)
      end

      it "adds status to mentioned users when status is enabled" do
        SiteSetting.enable_user_status = true

        serializer = described_class.new(message, scope: guardian, root: nil)
        json = serializer.as_json

        expect(json[:mentioned_users][0][:status]).not_to be_nil
        expect(json[:mentioned_users][0][:status][:description]).to eq(user_status.description)
        expect(json[:mentioned_users][0][:status][:emoji]).to eq(user_status.emoji)
      end

      it "does not add status to mentioned users when status is enabled" do
        SiteSetting.enable_user_status = false

        serializer = described_class.new(message, scope: guardian, root: nil)
        json = serializer.as_json

        expect(json[:mentioned_users][0][:status]).to be_nil
      end
    end
  end

  describe "threading data" do
    before { message_1.update!(thread: Fabricate(:chat_thread, channel: chat_channel)) }

    context "when the channel has threading_enabled false" do
      before { chat_channel.update!(threading_enabled: false) }

      it "does not include thread data" do
        serialized = described_class.new(message_1, scope: guardian, root: nil).as_json
        expect(serialized).not_to have_key(:thread_id)
      end
    end

    context "when the channel has threading_enabled true" do
      before { chat_channel.update!(threading_enabled: true) }

      it "does include thread data" do
        serialized = described_class.new(message_1, scope: guardian, root: nil).as_json
        expect(serialized).to have_key(:thread_id)
      end
    end
  end

  describe "broadcasted thread replies" do
    fab!(:thread) { Fabricate(:chat_thread, channel: chat_channel, title: "Thread title") }
    fab!(:thread_reply) { Fabricate(:chat_message, chat_channel: chat_channel, thread: thread) }
    fab!(:broadcasted_reply) do
      Fabricate(
        :chat_message,
        chat_channel: chat_channel,
        thread: thread,
        in_reply_to: thread_reply,
        broadcasted: true,
      )
    end

    before { chat_channel.update!(threading_enabled: true) }

    it "nests the thread only on its original message" do
      broadcasted = described_class.new(broadcasted_reply, scope: guardian, root: nil).as_json

      expect(broadcasted).not_to have_key(:thread)
      expect(broadcasted[:thread_id]).to eq(thread.id)
      expect(broadcasted[:thread_title]).to eq("Thread title")
      expect(broadcasted[:in_reply_to][:id]).to eq(thread_reply.id)

      original =
        described_class.new(
          thread.original_message,
          scope: guardian,
          root: nil,
          include_thread_original_message: true,
        ).as_json

      expect(original[:thread].as_json[:original_message][:id]).to eq(thread.original_message.id)
      expect(original[:thread].as_json[:preview]).to be_present
    end

    it "hides the referenced thread message once the thread is unreachable, but not from moderators" do
      thread.original_message.trash!

      serialized = described_class.new(broadcasted_reply, scope: guardian, root: nil).as_json

      expect(serialized[:id]).to eq(broadcasted_reply.id)
      expect(serialized).not_to have_key(:in_reply_to)
      expect(serialized[:thread_title]).to eq("Thread title")

      guardian_user.update!(moderator: true)
      serialized = described_class.new(broadcasted_reply, scope: guardian, root: nil).as_json

      expect(serialized[:in_reply_to][:id]).to eq(thread_reply.id)
    end

    it "keeps in_reply_to of a message outside any thread" do
      replied_to = Fabricate(:chat_message, chat_channel: chat_channel)
      message_1.update!(in_reply_to: replied_to)

      serialized = described_class.new(message_1, scope: guardian, root: nil).as_json

      expect(serialized[:in_reply_to][:id]).to eq(replied_to.id)
    end
  end
end
