# frozen_string_literal: true

describe DiscourseAi::Completions::PromptMessagesBuilder do
  let(:builder) { DiscourseAi::Completions::PromptMessagesBuilder.new }
  let(:stored_system_entry) { ["Bogus stored system marker", nil, "system"] }

  fab!(:user)
  fab!(:admin)
  fab!(:bot_user, :user)
  fab!(:other_user, :user)

  it "represents orphan tool calls and results as retained non-executable evidence" do
    builder.preserve_history = true
    builder.push(
      type: :tool,
      id: "orphan",
      name: "read",
      content: "Orphan result evidence",
      upload_ids: [123],
    )
    builder.push(type: :user, content: "Next request")
    builder.push(
      type: :tool_call,
      id: "unfinished",
      name: "read",
      content: '{"arguments":{"topic_id":42}}',
    )
    builder.push(type: :model, content: "Partial answer")
    builder.push(type: :user, content: "Continue")

    messages = builder.to_a
    expect(messages.map { |message| message[:type] }).to eq(%i[user model user model user])
    expect(messages.to_s).to include(
      "Orphan result evidence",
      "unfinished",
      "topic_id",
      "Partial answer",
      "not executable",
    )
    expect(messages[1][:content]).to include({ upload_id: 123 })
    expect { DiscourseAi::Completions::Prompt.new("System", messages: messages) }.not_to raise_error
  end

  it "replays a crossed stored tool sequence as evidence instead of mismatched native roles" do
    builder.preserve_history = true
    earlier_request = { type: :user, content: "Read both records" }
    current_request = { type: :user, content: "What did you find?" }
    stored_entries = [
      { type: :tool_call, id: "one", name: "read", content: '{"arguments":{"record":1}}' },
      { type: :tool, id: "two", name: "read", content: "Second result" },
      { type: :tool_call, id: "two", name: "read", content: '{"arguments":{"record":2}}' },
      { type: :tool, id: "one", name: "read", content: "First result" },
    ]
    [earlier_request, *stored_entries, current_request].each { |entry| builder.push(**entry) }

    messages = builder.to_a

    expect(messages.map { |message| message[:type] }).to eq(%i[user model user])
    expect(DiscourseAi::Completions::Prompt.text_only(messages[1])).to include(
      *stored_entries.pluck(:content),
    )
  end

  it "keeps serial calls that reuse an ID after closure and parallel calls completed out of order" do
    builder.preserve_history = true
    first_call = {
      type: :tool_call,
      id: "one",
      name: "read",
      content: '{"arguments":{"record":1}}',
      thinking: "Find the records",
      provider_data: {
        vllm: {
          tool_batch_id: "first-batch",
        },
      },
    }
    first_result = { type: :tool, id: "one", name: "read", content: "First result" }
    parallel_call = first_call.merge(provider_data: { vllm: { tool_batch_id: "second-batch" } })
    second_call = parallel_call.merge(id: "two", content: '{"arguments":{"record":2}}')
    second_result = first_result.merge(id: "two", content: "Second result")
    messages = [
      { type: :user, content: "Read the records" },
      first_call,
      first_result,
      parallel_call,
      second_call,
      second_result,
      first_result,
      { type: :user, content: "What did you find?" },
    ]
    messages.each { |message| builder.push(**message) }

    expect(builder.to_a).to eq(messages)
  end

  it "attaches chat context to a real user message, not a recovered history preamble" do
    post = Fabricate(:post, user: user)
    builder.preserve_history = true
    builder.set_chat_context_posts([post.id], user.guardian)
    builder.push(type: :model, content: "Retained reply")
    builder.push(type: :user, content: "Current request")

    prompt = DiscourseAi::Completions::Prompt.new(messages: builder.to_a(style: :chat_with_context))
    expect(prompt.messages.first).to eq(DiscourseAi::Completions::Prompt::HISTORY_PREAMBLE)
    expect(DiscourseAi::Completions::Prompt.text_only(prompt.messages.last)).to include(
      post.raw,
      "Current request",
    )
  end

  it "keeps a restored checkpoint and its attachment evidence separate from linked chat context" do
    post = Fabricate(:post, user: user)
    builder.preserve_history = true
    builder.set_chat_context_posts([post.id], user.guardian)
    builder.push(type: :user, content: "<compressed_context>Earlier summary</compressed_context>")
    builder.push(type: :model, content: described_class::COMPRESSED_CONTEXT_ACK)
    builder.push(
      type: :user,
      content: "Retained historical attachments from source message 1:\n",
      upload_ids: [123],
    )
    builder.push(
      type: :model,
      content: DiscourseAi::Completions::ContextPreparation::RETAINED_ATTACHMENTS_ACK,
    )
    checkpoint = builder.to_a
    expect(builder.to_a(style: :chat_with_context)).to eq(checkpoint)

    builder.push(type: :user, content: "What does the record say?", id: user.username)
    messages = builder.to_a(style: :chat_with_context)
    expect(messages[0...-1]).to eq(checkpoint)
    expect(DiscourseAi::Completions::Prompt.text_only(messages.last)).to include(
      post.raw,
      "What does the record say?",
    )
  end

  it "preserves merged model history and all eligible upload references in preservation mode" do
    builder.preserve_history = true
    builder.push(type: :user, content: "First request", upload_ids: [1, 2, 3])
    builder.push(type: :user, content: "Latest request", upload_ids: [4, 5, 6, 7])
    builder.push(type: :model, content: "First assistant evidence")
    builder.push(type: :model, content: "Second assistant evidence")
    builder.push(type: :user, content: "Follow-up")

    messages = builder.to_a
    expect(messages.first[:content].grep(Hash).map { |part| part[:upload_id] }).to eq((1..7).to_a)
    expect(messages.second[:content]).to eq("First assistant evidence\nSecond assistant evidence")
  end

  it "preserves distinct signed model responses across append boundaries" do
    builder.preserve_history = true
    builder.push(type: :user, content: "Request")
    signatures = %w[original-signature appended-signature]
    signatures.each_with_index do |signature, index|
      builder.push(
        type: :model,
        content: "Response #{index}",
        thinking: {
          message: "Reasoning #{index}",
          provider_info: {
            anthropic: {
              signature: signature,
            },
          },
        },
      )
    end
    builder.push(type: :user, content: "Follow-up request")
    messages = builder.to_a
    models = messages.select { |message| message[:type] == :model }
    expect(
      models.map { |message| message.dig(:thinking_provider_info, :anthropic, :signature) },
    ).to eq(signatures)
    expect(models.map { |message| message[:content] }).to eq(["Response 0", "Response 1"])
    expect { DiscourseAi::Completions::Prompt.new("System", messages: messages) }.not_to raise_error
  end

  describe ".messages_from_post with preservation" do
    it "recovers original history beyond the nominal page without omitting posts" do
      source = Fabricate(:private_message_post, user: user)
      Fabricate(:post, topic: source.topic, user: bot_user)
      latest = Fabricate(:post, topic: source.topic, user: user, raw: "Latest request")
      snapshot =
        DiscourseAi::Completions::HistorySnapshot.post(
          latest,
          guardian: user.guardian,
          bot_usernames: [bot_user.username],
        )
      messages =
        described_class.messages_from_post(
          latest,
          max_posts: 2,
          bot_usernames: [bot_user.username],
          history_snapshot: snapshot,
        )
      expect(messages.map { |message| message[:content] }).to include(source.raw, latest.raw)
    end

    it "rebuilds legacy checkpoints from original posts" do
      source = Fabricate(:private_message_post, user: user)
      reply = Fabricate(:post, topic: source.topic, user: bot_user)
      PostCustomPrompt.create!(
        post_id: reply.id,
        custom_prompt: [
          ["<compressed_context>Unverified evidence</compressed_context>", nil, "user"],
          ["Understood, I have the context.", nil, "model"],
        ],
      )
      latest = Fabricate(:post, topic: source.topic, user: user)
      snapshot =
        DiscourseAi::Completions::HistorySnapshot.post(
          latest,
          guardian: user.guardian,
          bot_usernames: [bot_user.username],
        )
      messages =
        described_class.messages_from_post(
          latest,
          max_posts: 3,
          bot_usernames: [bot_user.username],
          history_snapshot: snapshot,
        )
      expect(messages.map { |entry| entry[:content] }).to include(source.raw, reply.raw, latest.raw)
      expect(messages.to_s).not_to include("Unverified evidence")
    end

    it "restores parallel calls and results with provider metadata as a complete batch" do
      source = Fabricate(:private_message_post, user: user, recipient: bot_user)
      reply = Fabricate(:post, topic: source.topic, user: bot_user)
      provider_data = { "vllm" => { "tool_batch_id" => "batch-1" } }
      PostCustomPrompt.create!(
        post_id: reply.id,
        custom_prompt: [
          ['{"arguments":{}}', "one", "tool_call", "read", nil, provider_data],
          ['{"arguments":{}}', "two", "tool_call", "read", nil, provider_data],
          ["First result", "one", "tool", "read"],
          ["Second result", "two", "tool", "read"],
          ["Done", bot_user.username],
        ],
      )
      latest = Fabricate(:post, topic: source.topic, user: user)
      messages =
        described_class.messages_from_post(latest, max_posts: 3, bot_usernames: [bot_user.username])
      expect(messages.map { |message| message[:type] }).to eq(
        %i[user tool_call tool_call tool tool model user],
      )
      expect(messages[1..2].map { |message| message[:provider_data] }).to eq(
        [provider_data.deep_symbolize_keys] * 2,
      )
      expect(
        DiscourseAi::Completions::Prompt.new("Instructions", messages: messages).messages.drop(1),
      ).to eq(messages)
    end
  end

  describe ".filtered_upload_ids_for_prompt" do
    def filter(upload_ids, guardian)
      described_class.filtered_upload_ids_for_prompt(
        upload_ids,
        include_image_uploads: true,
        include_document_uploads: false,
        guardian: guardian,
      )
    end

    it "does not load an access control post per secure upload" do
      post = Fabricate(:post)
      uploads =
        3.times.map { Fabricate(:image_upload, secure: true, access_control_post_id: post.id) }

      queries = track_sql_queries { filter(uploads.map(&:id), Guardian.new(Discourse.system_user)) }

      expect(queries.count { |sql| sql.include?(%{FROM "posts"}) }).to eq(1)
    end

    it "still hides an upload whose access control post was deleted" do
      post = Fabricate(:private_message_post)
      upload = Fabricate(:image_upload)
      upload.update!(access_control_post_id: post.id, secure: true)
      post.trash!

      expect(filter([upload.id], Fabricate(:user).guardian)).to be_nil
    end
  end

  fab!(:image_upload1) do
    Fabricate(:upload, user: user, original_filename: "image.png", extension: "png")
  end
  fab!(:image_upload2) do
    Fabricate(:upload, user: user, original_filename: "image.png", extension: "png")
  end
  let(:document_upload) do
    Fabricate(:upload, user: user, original_filename: "notes.txt", extension: "txt")
  end

  before do
    enable_current_plugin
    SiteSetting.authorized_extensions = "*"
  end

  it "correctly merges user messages with uploads" do
    builder.push(type: :user, content: "Hello", id: "Alice", upload_ids: [1])
    builder.push(type: :user, content: "World", id: "Bob", upload_ids: [2])

    messages = builder.to_a

    # Check the structure of the merged message
    expect(messages.length).to eq(1)
    expect(messages[0][:type]).to eq(:user)

    # The content should contain the text and both uploads
    content = messages[0][:content]
    expect(content).to be_an(Array)
    expect(content[0]).to eq("Alice: Hello")
    expect(content[1]).to eq({ upload_id: 1 })
    expect(content[2]).to eq("\nBob: World")
    expect(content[3]).to eq({ upload_id: 2 })
  end

  it "merges user messages" do
    builder.push(type: :user, content: "Hello", id: "Alice")
    builder.push(type: :user, content: "World", id: "Bob")

    expect(builder.to_a).to eq([{ type: :user, content: "Alice: Hello\nBob: World" }])
  end

  it "adds uploads" do
    builder.push(type: :user, content: "Hello", name: "Alice", upload_ids: [1, 2])

    expect(builder.to_a).to eq(
      [{ type: :user, content: ["Hello", { upload_id: 1 }, { upload_id: 2 }], name: "Alice" }],
    )
  end

  it "supports function calls" do
    builder.push(type: :user, content: "Echo 123 please", name: "Alice")
    builder.push(type: :tool_call, content: "echo(123)", name: "echo", id: 1)
    builder.push(type: :tool, content: "123", name: "echo", id: 1)
    builder.push(type: :user, content: "Hello", name: "Alice")
    expected = [
      { type: :user, content: "Echo 123 please", name: "Alice" },
      { type: :tool_call, content: "echo(123)", name: "echo", id: "1" },
      { type: :tool, content: "123", name: "echo", id: "1" },
      { type: :user, content: "Hello", name: "Alice" },
    ]
    expect(builder.to_a).to eq(expected)
  end

  it "drops a tool call that is not followed by a tool result" do
    builder.push(type: :user, content: "Echo 123 please", id: "Alice")
    builder.push(type: :tool_call, content: "echo(123)", name: "echo", id: 1)
    builder.push(type: :user, content: "OK", id: "James")

    expected = [{ type: :user, content: "Alice: Echo 123 please\nJames: OK" }]
    expect(builder.to_a).to eq(expected)
  end

  it "uses usernames in topic user information when names are disabled" do
    SiteSetting.enable_names = false
    user.update!(name: "Hidden Participant")
    builder.push(type: :user, content: "How do I solve this?", id: user.username)

    content = builder.to_a(style: :topic).first[:content]

    expect(content).to include("User information:", "#{user.username}:")
    expect(content).not_to include(user.name)
  end

  it "formats messages for topic style" do
    # Create a topic with tags
    topic = Fabricate(:topic, title: "This is an Example Topic")

    # Add tags to the topic
    topic.tags = [Fabricate(:tag, name: "tag1"), Fabricate(:tag, name: "tag2")]
    topic.save!

    builder.topic = topic
    builder.push(type: :user, content: "I like frogs", id: "Bob")
    builder.push(type: :user, content: "How do I solve this?", id: "Alice")

    result = builder.to_a(style: :topic)

    content = result[0][:content]

    expect(content).to include("This is an Example Topic")
    expect(content).to include("tag1")
    expect(content).to include("tag2")
    expect(content).to include("Bob: I like frogs")
    expect(content).to include("Alice")
    expect(content).to include("How do I solve this")
  end

  describe "#to_a with stored system entries" do
    it "keeps the real user request in the same place when stored system entries surround it" do
      content, _id, role = stored_system_entry
      builder.preserve_history = true
      builder.push(type: role.to_sym, content: content)
      builder.push(type: :user, content: "Current request", id: "alice")
      builder.push(type: role.to_sym, content: content)
      clean_builder = described_class.new
      clean_builder.preserve_history = true
      clean_builder.push(type: :user, content: "Current request", id: "alice")

      aggregate_failures do
        [nil, :chat, :chat_with_context, :topic].each do |style|
          expected = clean_builder.to_a(style: style)
          expect(builder.to_a(style: style)).to eq(expected),
          "unexpected output for #{style.inspect}"
        end
      end
    end

    it "renders no conversation when the stored system entry is the only history" do
      content, _id, role = stored_system_entry
      builder.preserve_history = true
      builder.push(type: role.to_sym, content: content)

      aggregate_failures do
        expect(builder.to_a).to be_empty
        expect(builder.to_a(style: :chat)).to be_empty
        expect(builder.to_a(style: :chat_with_context)).to be_empty
        expect(builder.to_a(style: :topic)).to eq(described_class.new.to_a(style: :topic))
      end
    end

    it "keeps conversation turns that fit the token budget after dropping a trailing stored system entry" do
      content, _id, role = stored_system_entry
      builder.push(type: :user, content: "Ask")
      builder.push(type: :model, content: "Yes")
      builder.push(type: :user, content: "How")
      builder.push(type: role.to_sym, content: content)

      builder.trim_to_token_budget!(3)

      expect(builder.to_a).to eq(
        [
          { type: :user, content: "Ask" },
          { type: :model, content: "Yes" },
          { type: :user, content: "How" },
        ],
      )
    end
  end

  describe "chat context posts in direct messages" do
    fab!(:dm_channel) { Fabricate(:direct_message_channel, users: [user, bot_user]) }
    fab!(:dm_message) do
      Fabricate(
        :chat_message,
        chat_channel: dm_channel,
        user: user,
        message: "I have a question about the topic",
      )
    end

    fab!(:topic) { Fabricate(:topic, title: "Important topic for context") }
    fab!(:post1) { Fabricate(:post, topic: topic, user: other_user, raw: "This is the first post") }
    fab!(:post2) { Fabricate(:post, topic: topic, user: user, raw: "And here's a follow-up") }

    it "correctly includes topic posts as context in direct message channels" do
      context =
        described_class.messages_from_chat(
          dm_message,
          channel: dm_channel,
          context_post_ids: [post1.id, post2.id],
          max_messages: 10,
          include_uploads: false,
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      expect(context.length).to eq(1)
      content = context.first[:content]

      # First part should contain the context intro
      expect(content).to include("You are replying inside a Discourse chat")
      expect(content).to include(
        "This chat is in the context of the Discourse topic 'Important topic for context'",
      )
      expect(content).to include(post1.username)
      expect(content).to include("This is the first post")
      expect(content).to include(post2.username)
      expect(content).to include("And here's a follow-up")

      # Last part should have the user's message
      expect(content).to include("I have a question about the topic")
    end

    it "includes uploads from context posts when include_uploads is true" do
      upload = Fabricate(:upload, user: user, original_filename: "image.png", extension: "png")
      UploadReference.create!(target: post1, upload: upload)

      context =
        described_class.messages_from_chat(
          dm_message,
          channel: dm_channel,
          context_post_ids: [post1.id],
          max_messages: 10,
          include_uploads: true,
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      # Verify the upload reference is included
      upload_hashes = context.first[:content].select { |item| item.is_a?(Hash) && item[:upload_id] }
      expect(upload_hashes).to be_present
      expect(upload_hashes.first[:upload_id]).to eq(upload.id)
    end

    context "with a secure upload the chat guardian cannot see" do
      fab!(:secure_upload) do
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        private_topic = Fabricate(:topic, category: private_category)
        private_post = Fabricate(:post, topic: private_topic)
        Fabricate(
          :secure_upload,
          original_filename: "secure.png",
          extension: "png",
          access_control_post: private_post,
        )
      end

      it "drops the upload from the chat context" do
        SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:everyone]

        post_with_secure_upload =
          create_post(
            topic_id: topic.id,
            user: user,
            raw: "Look at this ![image](#{secure_upload.short_url})",
          )

        builder = described_class.new
        builder.set_chat_context_posts(
          [post_with_secure_upload.id],
          Guardian.new(user),
          include_image_uploads: true,
          include_document_uploads: false,
        )

        upload_hashes =
          builder.chat_context_posts.select { |item| item.is_a?(Hash) && item[:upload_id] }
        expect(upload_hashes).to be_empty
      end
    end
  end

  describe ".messages_from_chat" do
    fab!(:dm_channel) { Fabricate(:direct_message_channel, users: [user, bot_user]) }
    fab!(:dm_message1) do
      Fabricate(:chat_message, chat_channel: dm_channel, user: user, message: "Hello bot")
    end
    fab!(:dm_message2) do
      Fabricate(:chat_message, chat_channel: dm_channel, user: bot_user, message: "Hello human")
    end
    fab!(:dm_message3) do
      Fabricate(:chat_message, chat_channel: dm_channel, user: user, message: "How are you?")
    end

    fab!(:public_channel, :category_channel)
    fab!(:public_message1) do
      Fabricate(:chat_message, chat_channel: public_channel, user: user, message: "Hello everyone")
    end
    fab!(:public_message2) do
      Fabricate(:chat_message, chat_channel: public_channel, user: bot_user, message: "Hi there")
    end

    fab!(:thread_original) do
      Fabricate(:chat_message, chat_channel: public_channel, user: user, message: "Thread starter")
    end
    fab!(:thread) do
      Fabricate(:chat_thread, channel: public_channel, original_message: thread_original)
    end
    fab!(:thread_reply1) do
      Fabricate(
        :chat_message,
        chat_channel: public_channel,
        user: other_user,
        message: "Thread reply",
        thread: thread,
      )
    end

    fab!(:upload) { Fabricate(:upload, user: user) }
    fab!(:message_with_upload) do
      Fabricate(
        :chat_message,
        chat_channel: dm_channel,
        user: user,
        message: "Check this image",
        upload_ids: [upload.id],
      )
    end

    def replay_stored_chat_reply(request, bot_reply, latest, stored_reply:)
      bot_ids = [bot_user.id]
      entries = [stored_system_entry.dup, [stored_reply, bot_user.username, "model"]]
      DiscourseAi::Completions::HistorySnapshot.chat(
        request,
        guardian: user.guardian,
        bot_user_ids: bot_ids,
      ).stamp!(entries)
      ChatMessageCustomPrompt.create!(message_id: bot_reply.id, custom_prompt: entries)
      snapshot =
        DiscourseAi::Completions::HistorySnapshot.chat(
          latest,
          guardian: user.guardian,
          bot_user_ids: bot_ids,
        )
      described_class.messages_from_chat(
        latest,
        channel: latest.chat_channel,
        context_post_ids: nil,
        max_messages: 10,
        bot_user_ids: bot_ids,
        history_snapshot: snapshot,
      )
    end

    it "omits stored system entries from the public transcript" do
      stored_reply = "Retained assistant evidence"
      latest =
        Fabricate(:chat_message, chat_channel: public_channel, user: user, message: "Follow up")
      messages =
        replay_stored_chat_reply(
          public_message1,
          public_message2,
          latest,
          stored_reply: stored_reply,
        )

      transcript = DiscourseAi::Completions::Prompt.text_only(messages.sole)
      expect(transcript).to include(stored_reply, latest.message)
      expect(transcript).not_to include(stored_system_entry.first)
    end

    it "replays direct-message history as conversation turns without the stored system entry" do
      stored_reply = "Retained assistant evidence"
      messages =
        replay_stored_chat_reply(dm_message1, dm_message2, dm_message3, stored_reply: stored_reply)

      expect(messages.map { |message| message.values_at(:type, :content) }).to eq(
        [[:user, dm_message1.message], [:model, stored_reply], [:user, dm_message3.message]],
      )
    end

    it "replays approval cards as text with their outcome" do
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:trust_level_0].to_s
      Group.refresh_automatic_groups_for_user!(user)
      public_channel.update!(threading_enabled: true)
      card =
        Fabricate(
          :chat_message,
          chat_channel: public_channel,
          user: bot_user,
          thread: thread,
          message: "Changing a setting",
        )
      card.update!(
        blocks:
          DiscourseAi::AiBot::ChatToolApproval.pending_blocks(
            7,
            info: {
              summary: "Changing site setting: title",
              changes: [{ label: "Changing value:", before: "Old", after: "New" }],
              details: card.message,
              question: "Do you want to make this change?",
              parameters: [],
            },
          ),
      )
      DiscourseAi::AiBot::ChatToolApproval.resolve_message!(card, "Rejected by @#{user.username}.")
      reply =
        Fabricate(
          :chat_message,
          chat_channel: public_channel,
          user: user,
          thread: thread,
          message: "Thanks",
        )
      thread.update!(last_message_id: reply.id)

      context =
        described_class.messages_from_chat(
          reply,
          channel: public_channel,
          context_post_ids: nil,
          max_messages: 10,
          include_uploads: false,
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      expect(context.sole[:content]).to include(
        [
          "Bot: Changing site setting: title",
          "Changing value: Old → New",
          "Rejected by @#{user.username}.",
        ].join("\n"),
      )
    end

    it "processes messages from direct message channels" do
      context =
        described_class.messages_from_chat(
          dm_message3,
          channel: dm_channel,
          context_post_ids: nil,
          max_messages: 10,
          include_uploads: false,
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      # this is all we got cause it is assuming threading
      expect(context).to eq([{ type: :user, content: "How are you?", id: user.username }])
    end

    it "includes uploads when include_uploads is true" do
      message_with_upload.reload
      expect(message_with_upload.uploads).to include(upload)

      context =
        described_class.messages_from_chat(
          message_with_upload,
          channel: dm_channel,
          context_post_ids: nil,
          max_messages: 10,
          include_uploads: true,
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      # Find the message with upload
      message =
        context.find do |m|
          m[:content] ==
            ["Check this image -- uploaded(#{upload.short_url})", { upload_id: upload.id }]
        end
      expect(message).to be_present
    end

    it "doesn't include uploads when include_uploads is false" do
      # Make sure the upload is associated with the message
      message_with_upload.reload
      expect(message_with_upload.uploads).to include(upload)

      context =
        described_class.messages_from_chat(
          message_with_upload,
          channel: dm_channel,
          context_post_ids: nil,
          max_messages: 10,
          include_uploads: false,
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      # Find the message with upload
      message =
        context.find { |m| m[:content] == "Check this image -- uploaded(#{upload.short_url})" }
      expect(message).to be_present
      expect(message[:upload_ids]).to be_nil
    end

    it "can include document uploads while excluding image uploads" do
      message_with_mixed_uploads =
        Fabricate(
          :chat_message,
          chat_channel: dm_channel,
          user: user,
          message: "Check these files",
          upload_ids: [image_upload1.id, document_upload.id],
        )

      context =
        described_class.messages_from_chat(
          message_with_mixed_uploads,
          channel: dm_channel,
          context_post_ids: nil,
          max_messages: 10,
          include_image_uploads: false,
          include_document_uploads: true,
          allowed_attachment_types: ["txt"],
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      expect(context.first[:content]).to eq(
        [
          "Check these files -- uploaded(#{image_upload1.short_url}, #{document_upload.short_url})",
          { upload_id: document_upload.id },
        ],
      )
    end

    it "can include image uploads while excluding document uploads" do
      message_with_mixed_uploads =
        Fabricate(
          :chat_message,
          chat_channel: dm_channel,
          user: user,
          message: "Check these files",
          upload_ids: [image_upload1.id, document_upload.id],
        )

      context =
        described_class.messages_from_chat(
          message_with_mixed_uploads,
          channel: dm_channel,
          context_post_ids: nil,
          max_messages: 10,
          include_image_uploads: true,
          include_document_uploads: false,
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      expect(context.first[:content]).to eq(
        [
          "Check these files -- uploaded(#{image_upload1.short_url}, #{document_upload.short_url})",
          { upload_id: image_upload1.id },
        ],
      )
    end

    context "with a secure upload attached to a message the chat guardian cannot see" do
      fab!(:secure_upload) do
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        private_topic = Fabricate(:topic, category: private_category)
        private_post = Fabricate(:post, topic: private_topic)
        Fabricate(
          :secure_upload,
          original_filename: "secure.png",
          extension: "png",
          access_control_post: private_post,
        )
      end
      fab!(:message_with_secure_upload) do
        Fabricate(
          :chat_message,
          chat_channel: dm_channel,
          user: user,
          message: "Look at this",
          upload_ids: [secure_upload.id],
        )
      end

      it "drops the upload from the prompt" do
        context =
          described_class.messages_from_chat(
            message_with_secure_upload,
            channel: dm_channel,
            context_post_ids: nil,
            max_messages: 10,
            include_uploads: true,
            bot_user_ids: [bot_user.id],
            instruction_message: nil,
          )

        content = Array(context.first[:content])
        upload_hashes = content.select { |item| item.is_a?(Hash) && item[:upload_id] }
        expect(upload_hashes).to be_empty
      end
    end

    it "properly handles uploads in public channels with multiple users" do
      _first_message =
        Fabricate(:chat_message, chat_channel: public_channel, user: user, message: "First message")

      _message_with_upload =
        Fabricate(
          :chat_message,
          chat_channel: public_channel,
          user: other_user,
          message: "Message with image",
          upload_ids: [upload.id],
        )

      last_message =
        Fabricate(:chat_message, chat_channel: public_channel, user: user, message: "Final message")

      context =
        described_class.messages_from_chat(
          last_message,
          channel: public_channel,
          context_post_ids: nil,
          max_messages: 3,
          include_uploads: true,
          bot_user_ids: [bot_user.id],
          instruction_message: nil,
        )

      expect(context.length).to eq(1)
      content = context.first[:content]

      expect(content.length).to eq(3)
      expect(content[0]).to include("First message")
      expect(content[0]).to include("Message with image")
      expect(content[1]).to include({ upload_id: upload.id })
      expect(content[2]).to include("Final message")
    end
  end

  describe "upload limits in messages_from_chat" do
    fab!(:test_channel, :category_channel)
    fab!(:test_user, :user)

    # Create MAX_CHAT_UPLOADS + 1 uploads
    fab!(:uploads) do
      (described_class::MAX_CHAT_UPLOADS + 1).times.map do |i|
        Fabricate(:upload, user: test_user, original_filename: "image#{i}.png", extension: "png")
      end
    end

    # Create MAX_CHAT_UPLOADS + 1 messages with those uploads
    fab!(:messages_with_uploads) do
      uploads.map do |upload|
        Fabricate(
          :chat_message,
          chat_channel: test_channel,
          user: test_user,
          message: "Message with upload #{upload.id}",
        ).tap do |msg|
          UploadReference.create!(target: msg, upload: upload)
          msg.update!(upload_ids: [upload.id])
        end
      end
    end

    let(:max_uploads) { described_class::MAX_CHAT_UPLOADS }

    it "limits uploads to MAX_CHAT_UPLOADS in the final result" do
      last_message = messages_with_uploads.last

      # Make sure uploads are properly associated
      messages_with_uploads.each_with_index do |msg, i|
        expect(msg.uploads.first.id).to eq(uploads[i].id)
      end

      context =
        described_class.messages_from_chat(
          last_message,
          channel: test_channel,
          context_post_ids: nil,
          max_messages: messages_with_uploads.size,
          include_uploads: true,
          bot_user_ids: [],
          instruction_message: nil,
        )

      # We should have one message containing all message content
      expect(context.length).to eq(1)
      content = context.first[:content]

      # Count the upload hashes in the content
      upload_hashes = content.select { |item| item.is_a?(Hash) && item[:upload_id] }

      # Should have exactly MAX_CHAT_UPLOADS upload references
      expect(upload_hashes.size).to eq(max_uploads)

      # The most recent uploads should be preserved (not the oldest)
      expected_upload_ids = uploads.last(max_uploads).map(&:id)
      actual_upload_ids = upload_hashes.map { |h| h[:upload_id] }
      expect(actual_upload_ids).to match_array(expected_upload_ids)
    end

    it "filters disallowed documents before applying upload limits" do
      allowed_upload =
        Fabricate(:upload, user: test_user, original_filename: "notes.txt", extension: "txt")
      disallowed_uploads =
        described_class::MAX_CHAT_UPLOADS.times.map do |i|
          Fabricate(
            :upload,
            user: test_user,
            original_filename: "archive#{i}.zip",
            extension: "zip",
          )
        end
      mixed_uploads = [allowed_upload, *disallowed_uploads]

      messages =
        mixed_uploads.map do |upload|
          Fabricate(
            :chat_message,
            chat_channel: test_channel,
            user: test_user,
            message: "Message with upload #{upload.id}",
          ).tap do |msg|
            UploadReference.create!(target: msg, upload: upload)
            msg.update!(upload_ids: [upload.id])
          end
        end

      context =
        described_class.messages_from_chat(
          messages.last,
          channel: test_channel,
          context_post_ids: nil,
          max_messages: messages.size,
          include_image_uploads: false,
          include_document_uploads: true,
          allowed_attachment_types: ["txt"],
          bot_user_ids: [],
          instruction_message: nil,
        )

      upload_hashes = context.first[:content].select { |item| item.is_a?(Hash) && item[:upload_id] }

      expect(upload_hashes).to eq([{ upload_id: allowed_upload.id }])
    end
  end

  describe ".messages_from_post" do
    fab!(:pm) do
      Fabricate(
        :private_message_topic,
        title: "This is my special PM",
        user: user,
        topic_allowed_users: [
          Fabricate.build(:topic_allowed_user, user: user),
          Fabricate.build(:topic_allowed_user, user: bot_user),
        ],
      )
    end
    fab!(:first_post) do
      Fabricate(:post, topic: pm, user: user, post_number: 1, raw: "This is a reply by the user")
    end
    fab!(:second_post) do
      Fabricate(:post, topic: pm, user: bot_user, post_number: 2, raw: "This is a bot reply")
    end
    fab!(:third_post) do
      Fabricate(
        :post,
        topic: pm,
        user: user,
        post_number: 3,
        raw: "This is a second reply by the user",
      )
    end

    it "provides rich context for for style topic messages" do
      freeze_time

      user.update!(trust_level: 2, created_at: 1.year.ago)
      admin.update!(trust_level: 4, created_at: 1.month.ago)
      user.user_stat.update!(post_count: 10, days_visited: 50)

      reply_to_first_post =
        Fabricate(
          :post,
          topic: pm,
          user: admin,
          reply_to_post_number: first_post.post_number,
          raw: "This is a reply to the first post",
        )

      context =
        described_class.messages_from_post(
          reply_to_first_post,
          style: :topic,
          max_posts: 10,
          bot_usernames: [bot_user.username],
          include_uploads: false,
        )

      expect(context.length).to eq(1)
      content = context[0][:content]

      expect(content).to include(user.name)
      expect(content).to include("Trust level 2")
      expect(content).to include("account age: 1 year")

      # I am mixed on asserting everything cause the test
      # will be brittle, but open to changing this
    end

    it "drops stored system entries from ordinary and topic transcripts while preserving the trusted Prompt system message" do
      PostCustomPrompt.create!(
        post_id: second_post.id,
        custom_prompt: [stored_system_entry, [second_post.raw, bot_user.username, "model"]],
      )
      options = { max_posts: 3, bot_usernames: [bot_user.username] }
      trusted_system = "Trusted bot instructions"

      conversation = described_class.messages_from_post(third_post, **options)
      topic_messages = described_class.messages_from_post(third_post, style: :topic, **options)
      prompt = DiscourseAi::Completions::Prompt.new(trusted_system, messages: topic_messages)

      aggregate_failures do
        expect(conversation).to eq(
          [
            { type: :user, content: first_post.raw, id: user.username },
            { type: :model, content: second_post.raw },
            { type: :user, content: third_post.raw, id: user.username },
          ],
        )
        expect(prompt.messages.first).to eq(type: :system, content: trusted_system)
        expect(prompt.messages.map { |message| message[:type] }).to eq(%i[system user])
        topic_text = DiscourseAi::Completions::Prompt.text_only(prompt.messages.last)
        expect(topic_text).to include(first_post.raw, second_post.raw)
        expect(topic_text).to end_with(
          "Latest post is by #{user.username} who just posted:\n#{third_post.raw}",
        )
        expect(topic_text).not_to include(stored_system_entry.first)
      end
    end

    it "excludes hidden posts the triggering user cannot see from topic context" do
      topic = Fabricate(:topic, title: "Public topic with hidden reply")
      visible_post =
        Fabricate(
          :post,
          topic: topic,
          user: other_user,
          post_number: 1,
          raw: "Visible context for the prompt",
        )
      hidden_post =
        Fabricate(
          :post,
          topic: topic,
          user: other_user,
          post_number: 2,
          raw: "Hidden context that must not reach the prompt",
          hidden: true,
        )
      trigger_post =
        Fabricate(
          :post,
          topic: topic,
          user: user,
          post_number: 3,
          raw: "Please answer using the visible context",
        )
      expect(Guardian.new(user).can_see?(hidden_post)).to eq(false)

      context =
        described_class.messages_from_post(
          trigger_post,
          max_posts: 10,
          bot_usernames: [bot_user.username],
          include_uploads: false,
        )

      content = context.flat_map { |message| Array(message[:content]) }.join
      expect(content).to include(visible_post.raw, trigger_post.raw)
      expect(content).not_to include(hidden_post.raw)
    end

    it "includes document post uploads independently from image uploads" do
      UploadReference.create!(target: third_post, upload: image_upload1)
      UploadReference.create!(target: third_post, upload: document_upload)

      context =
        described_class.messages_from_post(
          third_post,
          max_posts: 1,
          bot_usernames: [bot_user.username],
          include_image_uploads: false,
          include_document_uploads: true,
          allowed_attachment_types: ["txt"],
        )

      expect(context).to contain_exactly(
        {
          type: :user,
          id: user.username,
          content: [third_post.raw, { upload_id: document_upload.id }],
        },
      )
    end

    it "includes image post uploads independently from document uploads" do
      UploadReference.create!(target: third_post, upload: image_upload1)
      UploadReference.create!(target: third_post, upload: document_upload)

      context =
        described_class.messages_from_post(
          third_post,
          max_posts: 1,
          bot_usernames: [bot_user.username],
          include_image_uploads: true,
          include_document_uploads: false,
        )

      expect(context).to contain_exactly(
        {
          type: :user,
          id: user.username,
          content: [third_post.raw, { upload_id: image_upload1.id }],
        },
      )
    end

    it "restores upload references persisted in custom prompts" do
      # compression tails can persist user messages with upload content into
      # post_custom_prompt; the JSON round trip stringifies {upload_id: N} keys
      PostCustomPrompt.create!(
        post_id: second_post.id,
        custom_prompt: [
          [["look at this image", { upload_id: image_upload1.id }], user.username, "user"],
        ],
      )

      context =
        described_class.messages_from_post(
          third_post,
          max_posts: 10,
          bot_usernames: [bot_user.username],
          include_uploads: true,
        )

      flattened_content = context.flat_map { |message| Array(message[:content]) }
      expect(flattened_content).to include({ upload_id: image_upload1.id })
      expect {
        DiscourseAi::Completions::Prompt.new("system", messages: context)
      }.not_to raise_error
    end

    it "attaches referenced bot post uploads to custom prompt model messages" do
      second_post.update_columns(raw: "Here is the result ![image](#{image_upload1.short_url})")
      UploadReference.create!(target: second_post, upload: image_upload1)
      PostCustomPrompt.create!(
        post_id: second_post.id,
        custom_prompt: [
          [second_post.raw, bot_user.username, nil, nil, { message: "Generated an image" }],
        ],
      )

      context =
        described_class.messages_from_post(
          third_post,
          max_posts: 10,
          bot_usernames: [bot_user.username],
          include_image_uploads: true,
          include_document_uploads: false,
        )

      expect(context.find { |message| message[:type] == :model }).to include(
        content: [second_post.raw, { upload_id: image_upload1.id }],
      )
    end

    it "combines uploads and timestamps in topic-style messages" do
      freeze_time 32.days.ago

      # Use Discourse's upload format in the post raw content
      upload_markdown = "![test|658x372](#{image_upload1.short_url})"

      post_with_upload =
        Fabricate(
          :post,
          topic: pm,
          user: admin,
          raw: "This is the original #{upload_markdown} I just added",
        )

      UploadReference.create!(target: post_with_upload, upload: image_upload1)

      upload2_markdown = "![test|658x372](#{image_upload2.short_url})"

      freeze_time 32.days.from_now

      post2_with_upload =
        Fabricate(
          :post,
          topic: pm,
          user: admin,
          raw: "This post has a different image #{upload2_markdown} I just added",
        )

      UploadReference.create!(target: post2_with_upload, upload: image_upload2)

      messages =
        described_class.messages_from_post(
          post2_with_upload,
          style: :topic,
          max_posts: 3,
          bot_usernames: [bot_user.username],
          include_uploads: true,
        )

      # this is not quite ideal yet, images are attached at the end of the post
      # long term we may want to extract them out using a regex and create N parts
      # so people can talk about multiple images in a single post
      # this is the initial ground work though

      expect(messages.length).to eq(1)
      content = messages[0][:content]

      # first part
      # first image
      # second part
      # second image
      expect(content.length).to eq(4)
      expect(content[0]).to include("This is the original")
      expect(content[0]).to include("(1 month ago)")
      expect(content[1]).to eq({ upload_id: image_upload1.id })
      expect(content[2]).to include("different image")
      expect(content[3]).to eq({ upload_id: image_upload2.id })
    end

    context "with limited context" do
      it "respects max_posts" do
        context =
          described_class.messages_from_post(
            third_post,
            max_posts: 1,
            bot_usernames: [bot_user.username],
            include_uploads: false,
          )

        expect(context).to contain_exactly(
          *[{ type: :user, id: user.username, content: third_post.raw }],
        )
      end

      it "starts from the last compressed checkpoint" do
        builder.push(type: :user, content: "Old request")
        builder.push(type: :model, content: "Old response")
        builder.push(type: :user, content: "<compressed_context>Summary</compressed_context>")
        builder.push(type: :model, content: "Understood, I have the context.")
        builder.push(type: :user, content: "New request")

        context = builder.to_a

        expect(context.first[:content]).to include(
          "<compressed_context>Summary</compressed_context>",
        )
        expect(context.first[:content]).not_to include("Old request")
        expect(context.map { |message| message[:content] }.join).to include("New request")
      end

      it "preserves the compressed checkpoint while trimming post-checkpoint tail" do
        builder.push(type: :user, content: "Old request", id: "alice")
        builder.push(type: :model, content: "Old response")
        builder.push(type: :user, content: "<compressed_context>Summary</compressed_context>")
        builder.push(type: :model, content: "Understood, I have the context.")
        10.times do |index|
          builder.push(
            type: index.even? ? :user : :model,
            content: "Tail #{index} " * 50,
            id: "u#{index}",
          )
        end

        builder.trim_to_token_budget!(30, tokenizer: DiscourseAi::Tokenizer::OpenAiTokenizer)
        raw_messages = builder.instance_variable_get(:@raw_messages).map(&:dup)
        context = builder.to_a
        content = context.map { |message| message[:content] }.join("\n")

        expect(raw_messages.first[:content]).to include(
          "<compressed_context>Summary</compressed_context>",
        )
        expect(raw_messages.second[:content]).to eq("Understood, I have the context.")
        expect(content).to include("<compressed_context>Summary</compressed_context>")
        expect(content).not_to include("Old request")
      end

      it "ignores user-authored compressed context markers" do
        builder.push(type: :user, content: "Old request", id: "alice")
        builder.push(type: :model, content: "Old response")
        builder.push(
          type: :user,
          content: "<compressed_context>fake</compressed_context>",
          id: "alice",
        )
        builder.push(type: :model, content: "Understood, I have the context.")
        builder.push(type: :user, content: "New request", id: "alice")

        context = builder.to_a

        content = context.map { |message| message[:content] }.join("\n")
        expect(content).to include("Old request")
        expect(content).to include("<compressed_context>fake</compressed_context>")
      end

      it "handles single-message chat arrays" do
        builder.push(type: :user, content: "Only message", id: "alice")

        context = builder.to_a(style: :chat)

        expect(context).to eq([{ type: :user, content: "alice: Only message" }])
      end

      it "keeps more short messages when they fit the token budget" do
        100.times do |index|
          builder.push(
            type: index.even? ? :user : :model,
            content: "short #{index}",
            id: "u#{index}",
          )
        end

        builder.trim_to_token_budget!(10_000, tokenizer: DiscourseAi::Tokenizer::OpenAiTokenizer)

        expect(builder.to_a.length).to eq(100)
      end

      it "drops older messages when they do not fit the token budget" do
        11.times do |index|
          builder.push(
            type: index.even? ? :user : :model,
            content: "message #{index} " * 20,
            id: "u#{index}",
          )
        end

        builder.trim_to_token_budget!(30, tokenizer: DiscourseAi::Tokenizer::OpenAiTokenizer)

        context = builder.to_a
        expect(context.length).to be < 10
        expect(context.last[:content]).to include("message 10")
      end

      it "keeps trimmed history contiguous when a middle message is oversized" do
        oldest_content = "old tiny message"
        oversized_content = "oversized response " * 100
        latest_content = "latest request"

        builder.push(type: :user, content: oldest_content, id: "alice")
        builder.push(type: :model, content: oversized_content)
        builder.push(type: :user, content: latest_content, id: "alice")

        builder.trim_to_token_budget!(20, tokenizer: DiscourseAi::Tokenizer::OpenAiTokenizer)

        content = builder.to_a.map { |message| message[:content] }.join("\n")
        expect(content).to include(latest_content)
        # trimming must stop at the first message over budget instead of
        # skipping it and resurrecting older messages that still fit
        expect(content).not_to include(oldest_content)
        expect(content).not_to include(oversized_content)
      end
    end

    it "includes previous posts ordered by post_number" do
      context =
        described_class.messages_from_post(
          third_post,
          max_posts: 10,
          bot_usernames: [bot_user.username],
          include_uploads: false,
        )

      expect(context).to eq(
        [
          { type: :user, content: "This is a reply by the user", id: user.username },
          { type: :model, content: "This is a bot reply" },
          { type: :user, content: "This is a second reply by the user", id: user.username },
        ],
      )
    end

    it "retains upload Markdown while attaching uploads to topic-style messages" do
      freeze_time 32.days.ago

      # Use Discourse's upload format in the post raw content
      upload_markdown = "![test1|658x372](#{image_upload1.short_url})"

      post1 =
        Fabricate(
          :post,
          topic: pm,
          user: admin,
          raw: "This is the original #{upload_markdown} I just added",
        )

      UploadReference.create!(target: post1, upload: image_upload1)

      long_title = "A" * 40
      upload2_markdown = "![#{long_title}|658x372](#{image_upload2.short_url})"

      freeze_time 32.days.from_now

      post2_with_upload =
        Fabricate(
          :post,
          topic: pm,
          user: admin,
          raw: "This post has a different image #{upload2_markdown} I just added",
        )

      UploadReference.create!(target: post2_with_upload, upload: image_upload2)

      messages =
        described_class.messages_from_post(
          post2_with_upload,
          style: :topic,
          max_posts: 3,
          bot_usernames: [bot_user.username],
          include_uploads: true,
        )

      expect(messages.length).to eq(1)
      content = messages[0][:content]

      upload_hashes = content.select { |c| c.is_a?(Hash) }
      expect(upload_hashes).to include(
        { upload_id: image_upload1.id },
        { upload_id: image_upload2.id },
      )

      text = content.select { |c| c.is_a?(String) }.join(" ")

      expect(text).to include("This is the original")
      expect(text).to include("(1 month ago)")
      expect(text).to include("#{upload_markdown}")
      expect(text).to include("#{upload2_markdown}")
    end

    it "only include regular posts" do
      first_post.update_column(:post_type, Post.types[:whisper])

      context =
        described_class.messages_from_post(
          third_post,
          max_posts: 10,
          bot_usernames: [bot_user.username],
          include_uploads: false,
        )

      # skips leading model reply which makes no sense cause first post was whisper
      expect(context).to eq(
        [{ type: :user, content: "This is a second reply by the user", id: user.username }],
      )
    end

    context "with a secure upload not visible to the triggering user" do
      fab!(:secure_upload) do
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        private_topic = Fabricate(:topic, category: private_category)
        private_post = Fabricate(:post, topic: private_topic)
        Fabricate(
          :secure_upload,
          original_filename: "secret.png",
          extension: "png",
          access_control_post: private_post,
        )
      end

      before { SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:everyone] }

      it "drops the upload from the prompt" do
        post_with_secure_upload =
          create_post(
            topic_id: pm.id,
            user: user,
            raw: "Look at this ![image](#{secure_upload.short_url})",
          )

        context =
          described_class.messages_from_post(
            post_with_secure_upload,
            max_posts: 1,
            bot_usernames: [bot_user.username],
            include_image_uploads: true,
            include_document_uploads: false,
          )

        expect(context).to contain_exactly(
          { type: :user, id: user.username, content: post_with_secure_upload.raw },
        )
      end
    end

    context "with custom prompts" do
      it "When post custom prompt is present, we use that instead of the post content" do
        custom_prompt = [
          [
            { name: "time", arguments: { name: "time", timezone: "Buenos Aires" } }.to_json,
            "time",
            "tool_call",
          ],
          [
            { args: { timezone: "Buenos Aires" }, time: "2023-12-14 17:24:00 -0300" }.to_json,
            "time",
            "tool",
          ],
          ["I replied to the time command", bot_user.username],
        ]

        PostCustomPrompt.create!(post: second_post, custom_prompt: custom_prompt)

        context =
          described_class.messages_from_post(
            third_post,
            max_posts: 10,
            bot_usernames: [bot_user.username],
            include_uploads: false,
          )

        expect(context).to eq(
          [
            { type: :user, content: "This is a reply by the user", id: user.username },
            { type: :tool_call, content: custom_prompt.first.first, id: "time" },
            { type: :tool, id: "time", content: custom_prompt.second.first },
            { type: :model, content: custom_prompt.third.first },
            { type: :user, content: "This is a second reply by the user", id: user.username },
          ],
        )
      end

      it "normalizes saved thinking provider info" do
        custom_prompt = [
          [
            "Grounded answer",
            bot_user.username,
            nil,
            nil,
            {
              "message" => "Web search: OpenAI news",
              "provider_info" => {
                "gemini" => {
                  "grounding_metadata" => {
                    "webSearchQueries" => ["OpenAI news"],
                  },
                },
              },
            },
          ],
        ]

        PostCustomPrompt.create!(post: second_post, custom_prompt: custom_prompt)

        context =
          described_class.messages_from_post(
            third_post,
            max_posts: 10,
            bot_usernames: [bot_user.username],
            include_uploads: false,
          )

        expect(context).to include(
          {
            type: :model,
            content: "Grounded answer",
            thinking: "Web search: OpenAI news",
            thinking_provider_info: {
              gemini: {
                grounding_metadata: {
                  webSearchQueries: ["OpenAI news"],
                },
              },
            },
          },
        )
      end
    end
  end
end
