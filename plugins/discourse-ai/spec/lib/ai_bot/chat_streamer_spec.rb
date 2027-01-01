# frozen_string_literal: true

RSpec.describe DiscourseAi::AiBot::ChatStreamer do
  fab!(:admin)
  fab!(:bot_user, :admin)
  fab!(:channel, :category_channel)
  fab!(:message) { Fabricate(:chat_message, chat_channel: channel, user: admin) }
  fab!(:dm_channel) { Fabricate(:direct_message_channel, users: [admin, bot_user]) }
  fab!(:dm_message) { Fabricate(:chat_message, chat_channel: dm_channel, user: admin) }

  let(:presence) { PresenceChannel.new("/chat-reply/#{dm_channel.id}") }
  let(:cancel_manager) { DiscourseAi::Completions::CancelManager.new }

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
  end

  def build_streamer
    described_class.new(
      message: dm_message,
      channel: dm_channel,
      guardian: bot_user.guardian,
      thread_id: nil,
      in_reply_to_id: nil,
      force_thread: false,
      cancel_manager:,
    )
  end

  it "clears typing when a reply contains only an approval request" do
    guardian = admin.guardian
    presence = PresenceChannel.new("/chat-reply/#{channel.id}")
    streamer =
      described_class.new(
        message: message,
        channel: channel,
        guardian: guardian,
        thread_id: nil,
        in_reply_to_id: message.id,
        force_thread: true,
      )

    expect(presence.count).to eq(1)
    expect { streamer.done }.to change { presence.count }.from(1).to(0)
    expect(streamer.reply).to be_nil
    expect { streamer.done }.not_to change { presence.count }
  end

  it "keeps the typing indicator alive past the presence timeout until the reply starts" do
    freeze_time
    stub_const(described_class, :PRESENCE_REFRESH_SECONDS, 0.05) do
      streamer = build_streamer

      freeze_time(45.seconds.from_now)
      sleep 0.2 # let the worker refresh presence at the new time
      freeze_time(30.seconds.from_now)
      PresenceChannel.auto_leave_all

      expect(presence.user_ids).to contain_exactly(bot_user.id)

      streamer << "Done."
      streamer.done

      expect(presence.user_ids).to be_empty
    end
  end

  describe "#tool_started" do
    it "shows what the bot is doing until the answer replaces it" do
      streamer = build_streamer

      streamer.tool_started("Search")
      reply = streamer.reply
      expect(reply.reload.message).to eq("_Search…_")
      expect(presence.user_ids).to contain_exactly(bot_user.id)

      streamer.tool_started("Read topic")
      streamer << "Here's what I found."
      expect(presence.user_ids).to be_empty

      expect(streamer.done).to eq(reply)
      expect(reply.reload.message).to eq("Here's what I found.")
    end

    it "keeps Markdown in a tool's name from breaking the status line" do
      streamer = build_streamer

      streamer.tool_started("Look up *starred* items")
      status_message = streamer.reply.reload

      expect(status_message.cooked).to eq("<p><em>Look up *starred* items…</em></p>")
      streamer.done(pending_approvals: 1)
    end

    it "brings the typing indicator back without changing an answer already started" do
      streamer = build_streamer

      streamer << "Let me check."
      expect(presence.user_ids).to be_empty

      streamer.tool_started("Search")
      expect(presence.user_ids).to contain_exactly(bot_user.id)

      streamer << " Found it."
      expect(presence.user_ids).to be_empty
      reply = streamer.done

      expect(reply.reload.message).to eq("Let me check. Found it.")
    end

    it "says the bot is waiting for approval when the turn ends with approvals and no answer" do
      streamer = build_streamer

      streamer.tool_started("Search")
      reply = streamer.done(pending_approvals: 2)

      expect(reply.reload.message).to eq(I18n.t("discourse_ai.ai_bot.tool_pending_approval"))
      expect(reply.streaming).to eq(false)
    end

    it "removes the status line when the turn ends without anything to show" do
      streamer = build_streamer

      streamer.tool_started("Search")
      status_message = streamer.reply

      expect(streamer.done).to be_nil
      expect(status_message.reload.deleted_at).to be_present
    end

    it "ends the turn when the reply is stopped while it shows a status line" do
      streamer = build_streamer

      streamer.tool_started("Search")
      # The worker thread can't see an update made inside the spec's transaction.
      Chat::Message.any_instance.stubs(:streaming).returns(false)
      streamer.tool_started("Read topic")
      streamer.done(pending_approvals: 1)

      expect(cancel_manager.cancelled?).to eq(true)
      expect(streamer.reply.reload.message).to eq("_Search…_")
    end

    it "replaces the status line with an error" do
      streamer = build_streamer

      streamer.tool_started("Search")
      streamer.paragraph("You've reached your limit.")
      reply = streamer.done

      expect(reply.reload.message).to eq("You've reached your limit.")
    end
  end

  describe "#long_running_progress" do
    it "replaces the tool status line until the answer starts" do
      streamer = build_streamer

      streamer.tool_started("Generate")
      streamer.long_running_progress("This can take a few minutes.")
      streamer.long_running_progress("Still going.")
      streamer << "Here is the result."
      reply = streamer.done

      expect(reply.reload.message).to eq("Here is the result.")
    end

    it "adds a note once after an answer has started" do
      streamer = build_streamer

      streamer << "Let me build that."
      streamer.long_running_progress("This can take a few minutes.")
      streamer.long_running_progress("Still going.")
      streamer << "Here is the result."
      reply = streamer.done

      expect(reply.reload.message).to eq(
        "Let me build that.\n\n_This can take a few minutes._\n\nHere is the result.",
      )
    end
  end

  describe "#track_tools" do
    it "reports tools as they start and long-running tools' progress" do
      streamer = build_streamer
      context = DiscourseAi::Agents::BotContext.new(user: admin)
      streamer.track_tools(context)

      quick_tool = mock("quick_tool", summary: "Search")
      quick_tool.stubs(:class).returns(stub(long_running?: false))
      slow_tool = mock("slow_tool")
      slow_tool.stubs(:class).returns(stub(long_running?: true))

      context.tool_started_callback.call(quick_tool)
      expect(streamer.reply.reload.message).to eq("_Search…_")

      context.tool_progress_callback.call(quick_tool, "Found 3 results")
      context.tool_progress_callback.call(slow_tool, "This can take a few minutes.")
      streamer.done(pending_approvals: 1)

      expect(streamer.reply.reload.message).to eq(
        I18n.t("discourse_ai.ai_bot.tool_pending_approval"),
      )
    end
  end

  it "finishes streaming a non-staff bot reply when the thread original is trashed mid-stream" do
    non_staff_bot =
      User.create!(
        id: -101,
        username: "non_staff_ai_bot",
        email: "non_staff_ai_bot@example.invalid",
        trust_level: TrustLevel[4],
        active: true,
        approved: true,
      )
    member = Fabricate(:user)
    bot_dm_channel = Fabricate(:direct_message_channel, users: [member, non_staff_bot])
    prompt = Fabricate(:chat_message, chat_channel: bot_dm_channel, user: member, message: "Hi")

    streamer =
      described_class.new(
        message: prompt,
        channel: bot_dm_channel,
        guardian: non_staff_bot.guardian,
        thread_id: nil,
        in_reply_to_id: prompt.id,
        force_thread: true,
        cancel_manager:,
      )

    streamer << "Hello"
    prompt.trash!(member)
    streamer << " world"
    reply = streamer.done

    reloaded = Chat::Message.with_deleted_threads.find(reply.id)
    expect(reloaded.streaming).to eq(false)
    expect(reloaded.message).to eq("Hello world")
  end

  it "removes a non-staff bot tool status when the thread original is trashed before completion" do
    non_staff_bot =
      User.create!(
        id: -102,
        username: "non_staff_bot_2",
        email: "non_staff_bot_2@example.invalid",
        trust_level: TrustLevel[4],
        active: true,
        approved: true,
      )
    member = Fabricate(:user)
    bot_dm_channel = Fabricate(:direct_message_channel, users: [member, non_staff_bot])
    prompt = Fabricate(:chat_message, chat_channel: bot_dm_channel, user: member, message: "Hi")

    streamer =
      described_class.new(
        message: prompt,
        channel: bot_dm_channel,
        guardian: non_staff_bot.guardian,
        thread_id: nil,
        in_reply_to_id: prompt.id,
        force_thread: true,
        cancel_manager:,
      )

    streamer.tool_started("Search")
    status_id = streamer.reply.id
    prompt.trash!(member)

    expect(streamer.done).to be_nil
    expect(Chat::Message.with_deleted.find(status_id).trashed?).to eq(true)
  end
end
