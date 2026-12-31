# frozen_string_literal: true

describe Chat::Message do
  fab!(:message) { Fabricate(:chat_message, message: "hey friend, what's up?!") }

  it { is_expected.to have_many(:chat_mentions).dependent(:destroy) }
  it { is_expected.to have_one(:message_search_data).dependent(:destroy) }

  it "supports custom fields" do
    message.custom_fields["test"] = "test"
    message.save_custom_fields
    loaded_message = Chat::Message.find(message.id)
    expect(loaded_message.custom_fields["test"]).to eq("test")
    expect(Chat::MessageCustomField.first.message.id).to eq(message.id)
  end

  describe "normalization" do
    context "when normalizing blocks" do
      it "adds a schema version to the blocks" do
        message.update!(
          blocks: [
            {
              type: "actions",
              elements: [{ text: { text: "Foo", type: "plain_text" }, type: "button" }],
            },
          ],
        )

        expect(message.blocks[0]["schema_version"]).to eq(1)
      end

      it "adds a schema version to the elements" do
        message.update!(
          blocks: [
            {
              type: "actions",
              elements: [{ text: { text: "Foo", type: "plain_text" }, type: "button" }],
            },
          ],
        )

        expect(message.blocks[0]["elements"][0]["schema_version"]).to eq(1)
      end

      it "adds a block_id if not present" do
        message.update!(
          blocks: [
            {
              type: "actions",
              elements: [{ text: { text: "Foo", type: "plain_text" }, type: "button" }],
            },
          ],
        )

        expect(message.blocks[0]["block_id"]).to be_present
      end

      it "adds an action_id if not present" do
        message.update!(
          blocks: [
            {
              type: "actions",
              elements: [{ text: { text: "Foo", type: "plain_text" }, type: "button" }],
            },
          ],
        )

        expect(message.blocks[0]["elements"][0]["action_id"]).to be_present
      end
    end
  end

  describe "validations" do
    subject(:message) { described_class.new(message: "") }

    let(:blocks) { nil }

    def button_blocks(style: nil, icon: nil)
      button = { type: "button", text: { text: "Foo", type: "plain_text" } }
      button[:style] = style if style
      button[:icon] = icon if icon

      [{ type: "actions", elements: [button] }]
    end

    it { is_expected.to validate_length_of(:cooked).is_at_most(20_000) }

    context "when button presentation is provided" do
      it "allows every supported style and an icon at the maximum length" do
        aggregate_failures do
          Chat::Schemas::BUTTON_STYLES.each do |style|
            expect(message).to allow_value(
              button_blocks(style:, icon: "a" * Chat::Schemas::BUTTON_ICON_MAX_LENGTH),
            ).for(:blocks)
          end
        end
      end

      it "rejects an unsupported style" do
        expect(message).not_to allow_value(button_blocks(style: "warning")).for(:blocks)
      end

      it "rejects an icon longer than 255 characters" do
        expect(message).not_to allow_value(button_blocks(icon: "a" * 256)).for(:blocks)
      end
    end

    context "when blocks format is invalid" do
      let(:blocks) { [{ type: "actions", elements: [{ type: "buttoxn" }] }] }

      it do
        is_expected.to_not allow_value(blocks).for(:blocks).with_message(
          [
            "value at `/0/elements/0/type` is not one of: [\"button\"]",
            "object at `/0/elements/0` is missing required properties: text",
            "value at `/0/type` is not one of: [\"informative\"]",
            "value at `/0/elements/0/type` is not one of: [\"category\"]",
            "object at `/0/elements/0` is missing required properties: title, color",
            "value at `/0/type` is not one of: [\"confirmation\"]",
            "value at `/0/elements/0/type` is not one of: [\"button\"]",
            "object at `/0/elements/0` is missing required properties: text",
            "object at `/0` is missing required properties: title, question, parameters",
          ],
        )
      end
    end

    context "when action_id is duplicated" do
      let(:blocks) do
        [
          {
            type: "actions",
            elements: [
              { type: "button", text: { text: "Foo", type: "plain_text" }, action_id: "foo" },
              { type: "button", text: { text: "Foo", type: "plain_text" }, action_id: "foo" },
            ],
          },
        ]
      end

      it do
        is_expected.to_not allow_value(blocks).for(:blocks).with_message(
          "have duplicated action_id: foo",
        )
      end
    end

    context "when block_id is duplicated" do
      let(:blocks) do
        [
          {
            type: "actions",
            block_id: "foo",
            elements: [{ type: "button", text: { text: "Foo", type: "plain_text" } }],
          },
          {
            type: "actions",
            block_id: "foo",
            elements: [{ type: "button", text: { text: "Foo", type: "plain_text" } }],
          },
        ]
      end

      it do
        is_expected.to_not allow_value(blocks).for(:blocks).with_message(
          "have duplicated block_id: foo",
        )
      end
    end

    context "with watched words" do
      fab!(:watched_word) do
        Fabricate(:watched_word, word: "badword", action: WatchedWord.actions[:block])
      end

      let(:text) { "this message contains badword and should be blocked" }

      it "validates watched words for regular users" do
        regular_user = Fabricate(:user)
        message =
          Chat::Message.new(
            chat_channel: Fabricate(:chat_channel),
            user: regular_user,
            message: text,
          )

        expect(message).not_to be_valid
      end

      it "skips watched words validation for bot users" do
        bot_user = Fabricate(:user, id: -999)
        message =
          Chat::Message.new(chat_channel: Fabricate(:chat_channel), user: bot_user, message: text)

        message.validate_message

        expect(message).to be_valid
      end
    end
  end

  describe ".in_thread?" do
    context "when in a thread enabled channel" do
      fab!(:message) do
        Fabricate(
          :chat_message,
          thread_id: 1,
          chat_channel: Fabricate(:chat_channel, threading_enabled: true),
        )
      end

      it "returns true for messages in a thread" do
        expect(message.in_thread?).to eq(true)
      end

      it "returns false for messages not in a thread" do
        message.update!(thread_id: nil)
        expect(message.in_thread?).to eq(false)
      end
    end

    context "when the thread is forced" do
      fab!(:message) { Fabricate(:chat_message, thread: Fabricate(:chat_thread, force: true)) }

      it "returns true for messages in a thread" do
        expect(message.in_thread?).to eq(true)
      end

      it "returns false for messages not in a thread" do
        message.update!(thread_id: nil)
        expect(message.in_thread?).to eq(false)
      end
    end
  end

  describe ".excluding_deleted_threads" do
    fab!(:threading_channel) { Fabricate(:chat_channel, threading_enabled: true) }
    fab!(:original_message) do
      Fabricate(:chat_message, chat_channel: threading_channel, message: "original message")
    end
    fab!(:thread) do
      Fabricate(:chat_thread, channel: threading_channel, original_message: original_message)
    end
    fab!(:reply) do
      Fabricate(
        :chat_message,
        chat_channel: threading_channel,
        thread: thread,
        message: "reply message",
      )
    end

    it "keeps the reply while the original message is visible" do
      expect(described_class.excluding_deleted_threads).to include(reply)
    end

    it "excludes the reply when the original message is trashed" do
      original_message.trash!

      expect(described_class.excluding_deleted_threads).not_to include(reply)
    end

    it "includes the reply again once the original message is recovered" do
      original_message.trash!
      original_message.recover!

      expect(described_class.excluding_deleted_threads).to include(reply)
    end

    it "excludes the reply when the original message was purged" do
      original_message.destroy!

      expect(described_class.excluding_deleted_threads).not_to include(reply)
    end

    it "excludes replies of forced threads in a channel with threading disabled" do
      channel = Fabricate(:chat_channel)
      original = Fabricate(:chat_message, chat_channel: channel)
      forced_thread =
        Fabricate(:chat_thread, channel: channel, original_message: original, force: true)
      forced_reply = Fabricate(:chat_message, chat_channel: channel, thread: forced_thread)
      original.trash!

      expect(described_class.excluding_deleted_threads).not_to include(forced_reply)
    end

    it "keeps replies in a channel with threading disabled" do
      channel = Fabricate(:chat_channel)
      original = Fabricate(:chat_message, chat_channel: channel)
      inline_thread = Fabricate(:chat_thread, channel: channel, original_message: original)
      inline_reply = Fabricate(:chat_message, chat_channel: channel, thread: inline_thread)
      original.trash!

      expect(described_class.excluding_deleted_threads).to include(inline_reply)
    end

    it "keeps messages that are not in a thread" do
      expect(described_class.excluding_deleted_threads).to include(original_message)
    end

    it "fails closed by default and allows explicit opt out without dropping other filters" do
      individually_trashed_reply =
        Fabricate(:chat_message, chat_channel: threading_channel, thread: thread)
      other_thread_message = Fabricate(:chat_message, chat_channel: threading_channel)
      individually_trashed_reply.trash!
      original_message.trash!

      expect(described_class.where(thread_id: thread.id)).to be_empty
      expect(threading_channel.chat_messages).to contain_exactly(other_thread_message)
      expect(described_class.where(thread_id: thread.id).with_deleted_threads).to contain_exactly(
        reply,
      )
      expect(described_class.where(thread_id: thread.id).with_deleted).to contain_exactly(
        original_message,
        reply,
        individually_trashed_reply,
      )

      original_message.recover!
      expect(described_class.where(thread_id: thread.id)).to contain_exactly(
        original_message,
        reply,
      )
    end

    it "applies deleted thread exclusion to aliased self joins" do
      channel_message =
        Fabricate(:chat_message, chat_channel: threading_channel, in_reply_to: reply)
      original_message.trash!

      expect(described_class.joins(:in_reply_to).where(id: channel_message.id)).to be_empty
    end
  end

  describe "#cook" do
    fab!(:editor, :user)

    it "uses the message author for a /me command after another user edits it" do
      message.message = "/me waves"
      message.last_editor = editor
      message.cook

      expect(message.cooked).to match_html(
        %(<p><em class="chat-message-action">#{message.user.username} waves</em></p>),
      )
    end

    it "does not resolve a hashtag the author cannot see when the last editor can" do
      category = Fabricate(:private_category, group: Fabricate(:group), name: "Secret Plans")
      message.message = "##{category.slug}"
      message.last_editor = Fabricate(:admin)
      message.cook

      expect(message.cooked).not_to include(category.name)
    end
  end

  describe ".cook" do
    context "with hotlinked media blocked" do
      before { SiteSetting.block_hotlinked_media = true }

      it "blocks protocol-relative media" do
        cooked = described_class.cook(<<~MD)
            ![alt text|audio](//evil.example/audio.mp3)

            ![alt text](//evil.example/image.png)

            ![alt text|audio](https://example.com/audio.mp3)
          MD

        expect(cooked).not_to have_tag("[src^='//']")
        expect(cooked).to have_tag(
          "audio source",
          with: {
            PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/audio.mp3",
          },
        )
        expect(cooked).to have_tag(
          "img",
          with: {
            PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/image.png",
          },
        )
        expect(cooked).to have_tag(
          "audio source",
          with: {
            PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "https://example.com/audio.mp3",
          },
        )
      end
    end

    context "with a /me command" do
      it "renders the action with the author's username" do
        cooked = described_class.cook("/me waves", author_username: "ducks")

        expect(cooked).to match_html('<p><em class="chat-message-action">ducks waves</em></p>')
      end

      it "supports inline Markdown in the action" do
        cooked = described_class.cook("/me waves **enthusiastically**", author_username: "ducks")

        expect(cooked).to match_html(
          '<p><em class="chat-message-action">ducks waves <strong>enthusiastically</strong></em></p>',
        )
      end

      it "keeps links inline with the action" do
        cooked = described_class.cook("/me visits https://example.com", author_username: "ducks")

        expect(cooked).to match_html(
          '<p><em class="chat-message-action">ducks visits <a href="https://example.com" rel="noopener nofollow ugc">https://example.com</a></em></p>',
        )
      end

      it "does not match other commands or multiline messages" do
        expect(described_class.cook("/message waves", author_username: "ducks")).to match_html(
          "<p>/message waves</p>",
        )
        expect(described_class.cook("hello /me waves", author_username: "ducks")).to match_html(
          "<p>hello /me waves</p>",
        )
        expect(described_class.cook("/me waves\nhello", author_username: "ducks")).to match_html(
          "<p>/me waves<br>\nhello</p>",
        )
      end
    end

    context "with text expansion slash commands" do
      it "expands /shrug with or without preceding text" do
        expect(described_class.cook("/shrug")).to match_html("<p>¯\\_(ツ)_/¯</p>")
        expect(described_class.cook("/shrug not sure")).to match_html("<p>not sure ¯\\_(ツ)_/¯</p>")
      end

      it "expands /tableflip with or without preceding text" do
        expect(described_class.cook("/tableflip")).to match_html("<p>(╯°□°)╯︵ ┻━┻</p>")
        expect(described_class.cook("/tableflip enough")).to match_html(
          "<p>enough (╯°□°)╯︵ ┻━┻</p>",
        )
      end

      it "supports inline Markdown in preceding text" do
        expect(described_class.cook("/shrug **maybe**")).to match_html(
          "<p><strong>maybe</strong> ¯\\_(ツ)_/¯</p>",
        )
      end

      it "only matches commands at the start of single-line messages" do
        expect(described_class.cook("hello /shrug")).to match_html("<p>hello /shrug</p>")
        expect(described_class.cook("/shrugging")).to match_html("<p>/shrugging</p>")
        expect(described_class.cook("/tableflip\nhello")).to match_html(
          "<p>/tableflip<br>\nhello</p>",
        )
      end
    end

    context "with enable_emoji_shortcuts site setting" do
      context "when enabled" do
        before { SiteSetting.enable_emoji_shortcuts = true }

        it "converts emoji shortcuts to emoji" do
          cooked = described_class.cook <<~MD
            emoji shortcut :)
          MD

          expected =
            "<p>emoji shortcut <img src=\"/images/emoji/twitter/slight_smile.png?v=#{Emoji::EMOJI_VERSION}\" title=\":slight_smile:\" class=\"emoji\" alt=\":slight_smile:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>"
          expect(cooked).to match(expected)
        end
      end

      context "when disabled" do
        before { SiteSetting.enable_emoji_shortcuts = false }

        it "does not convert emoji shortcuts" do
          cooked = described_class.cook <<~MD
            emoji shortcut :)
          MD

          expect(cooked).to match("<p>emoji shortcut :)</p>")
        end
      end

      it "respects the emoji shortcuts setting inside a chat quote" do
        raw = <<~MD
          [chat quote="alice;101;2023-12-01T21:10:53Z"]
          Hello :-)
          [/chat]
        MD

        quote_body =
          Nokogiri::HTML5.fragment(described_class.cook(raw)).at_css(".chat-transcript-messages")
        expect(quote_body.at_css("img.emoji")&.[]("alt")).to eq(":slight_smile:")

        SiteSetting.enable_emoji_shortcuts = false

        quote_body =
          Nokogiri::HTML5.fragment(described_class.cook(raw)).at_css(".chat-transcript-messages")
        expect(quote_body.text.strip).to eq("Hello :-)")
      end
    end

    it "does not support HTML tags" do
      cooked = described_class.cook("<h1>test</h1>")

      expect(cooked).to eq("<p>&lt;h1&gt;test&lt;/h1&gt;</p>")
    end

    it "correctly extracts mentions with dots" do
      user = Fabricate(:user)
      cooked = described_class.cook("@#{user.username}...test")

      expect(cooked).to eq(
        "<p><a class=\"mention\" href=\"/u/#{user.username}\">@#{user.username}</a>…test</p>",
      )
    end

    it "supports kbd" do
      cooked = described_class.cook <<~MD
      <kbd>Esc</kbd> is pressed
      MD

      expect(cooked).to match_html <<~HTML
      <p><kbd>Esc</kbd> is pressed</p>
      HTML
    end

    it "escapes inline HTML tags other than the supported ones" do
      cooked = described_class.cook("<b>bold</b> <kbdx>lookalike</kbdx>")

      expect(cooked).to eq("<p>&lt;b&gt;bold&lt;/b&gt; &lt;kbdx&gt;lookalike&lt;/kbdx&gt;</p>")
    end

    context "when message is made by a bot user" do
      it "supports headings" do
        cooked = described_class.cook(<<~MD, user_id: -1)
        # h1
        ## h2
        ### h3
        #### h4
        ##### h5
        ###### h6
        MD

        expect(cooked).to match_html <<~HTML
        <h1><a name="h1-1" class="anchor" href="#h1-1" aria-label="Heading link"></a>h1</h1>
        <h2><a name="h2-2" class="anchor" href="#h2-2" aria-label="Heading link"></a>h2</h2>
        <h3><a name="h3-3" class="anchor" href="#h3-3" aria-label="Heading link"></a>h3</h3>
        <h4><a name="h4-4" class="anchor" href="#h4-4" aria-label="Heading link"></a>h4</h4>
        <h5><a name="h5-5" class="anchor" href="#h5-5" aria-label="Heading link"></a>h5</h5>
        <h6><a name="h6-6" class="anchor" href="#h6-6" aria-label="Heading link"></a>h6</h6>
        HTML
      end

      it "cooks the grid bbcode" do
        cooked = described_class.cook("[grid]\ntest\n[/grid]", user_id: -1)

        expect(cooked).to match_html <<~HTML
        <div class="d-image-grid">
        <p>test</p>
        </div>
        HTML
      end
    end

    it "doesn't support headings" do
      cooked = described_class.cook("# test")

      expect(cooked).to match_html <<~HTML
      <p># test</p>
      HTML
    end

    it "doesn't turn a line above dashes into a heading" do
      cooked = described_class.cook("thanks\n--\nBob")

      expect(cooked).to match_html <<~HTML
      <p>thanks<br>
      –<br>
      Bob</p>
      HTML
    end

    it "doesn't support grid" do
      cooked = described_class.cook("[grid]\ntest\n[/grid]")

      expect(cooked).to match_html <<~HTML
      <p>[grid]<br>test<br>[/grid]</p>
      HTML
    end

    it "supports horizontal replacement" do
      cooked = described_class.cook("---")

      expect(cooked).to eq("<p>—</p>")
    end

    it "supports escape sequence" do
      cooked = described_class.cook('\*test\*')

      expect(cooked).to eq("<p>*test*</p>")
    end

    it "supports backticks rule" do
      cooked = described_class.cook("`test`")

      expect(cooked).to eq("<p><code>test</code></p>")
    end

    it "supports fence rule" do
      cooked = described_class.cook(<<~RAW)
      ```
      something = test
      ```
      RAW

      expect(cooked).to eq(<<~COOKED.chomp)
      <pre><code class="lang-auto">something = test
      </code></pre>
      COOKED
    end

    it "supports fence rule with language support" do
      cooked = described_class.cook(<<~RAW)
      ```ruby
      Widget.triangulate(argument: "no u")
      ```
      RAW

      expect(cooked).to eq(<<~COOKED.chomp)
      <pre data-code-wrap="ruby"><code class="lang-ruby">Widget.triangulate(argument: "no u")
      </code></pre>
      COOKED
    end

    it "supports code rule" do
      cooked = described_class.cook("    something = test")

      expect(cooked).to eq("<pre><code>something = test\n</code></pre>")
    end

    it "supports blockquote rule" do
      cooked = described_class.cook("> a quote")

      expect(cooked).to eq("<blockquote>\n<p>a quote</p>\n</blockquote>")
    end

    it "supports quote bbcode" do
      topic = Fabricate(:topic, title: "Some quotable topic")
      post = Fabricate(:post, topic: topic)
      SiteSetting.external_system_avatars_url = ""
      avatar_src =
        "//test.localhost#{User.system_avatar_template(post.user.username).gsub("{size}", "48")}"

      cooked = described_class.cook(<<~RAW)
      [quote="#{post.user.username}, post:#{post.post_number}, topic:#{topic.id}"]
      Mark me...this will go down in history.
      [/quote]
      RAW

      expect(cooked).to eq(<<~COOKED.chomp)
      <aside class="quote no-group" data-username="#{post.user.username}" data-post="#{post.post_number}" data-topic="#{topic.id}">
      <div class="title">
      <div class="quote-controls"></div>
      <img alt="" width="24" height="24" src="#{avatar_src}" class="avatar"><a href="http://test.localhost/t/some-quotable-topic/#{topic.id}/#{post.post_number}">#{topic.title}</a></div>
      <blockquote>
      <p>Mark me…this will go down in history.</p>
      </blockquote>
      </aside>
      COOKED
    end

    it "supports chat transcripts" do
      chat_channel = Fabricate(:category_channel, name: "testchannel")
      user = Fabricate(:user, username: "chatbbcodeuser")
      user2 = Fabricate(:user, username: "otherbbcodeuser")
      avatar_src =
        "//test.localhost#{User.system_avatar_template(user.username).gsub("{size}", "48")}"
      avatar_src2 =
        "//test.localhost#{User.system_avatar_template(user2.username).gsub("{size}", "48")}"
      msg1 =
        Fabricate(
          :chat_message,
          chat_channel: chat_channel,
          message: "this is the first message",
          user: user,
        )
      msg2 =
        Fabricate(
          :chat_message,
          chat_channel: chat_channel,
          message: "and another cool one",
          user: user2,
        )
      other_messages_to_quote = [msg1, msg2]
      cooked =
        described_class.cook(
          Chat::TranscriptService.new(
            chat_channel,
            Fabricate(:user),
            messages_or_ids: other_messages_to_quote.map(&:id),
          ).generate_markdown,
        )

      expect(cooked).to eq(<<~COOKED.chomp)
        <div class="chat-transcript chat-transcript-chained" data-message-id="#{msg1.id}" data-username="chatbbcodeuser" data-datetime="#{msg1.created_at.iso8601}" data-chained="true" data-channel-name="testchannel" data-channel-id="#{chat_channel.id}" data-multiquote="true">
        <div class="chat-transcript-meta">
        Originally sent in <a href="/chat/c/-/#{chat_channel.id}">testchannel</a></div>
        <div class="chat-transcript-user">
        <div class="chat-transcript-user-avatar">
        <img alt="" width="24" height="24" src="#{avatar_src}" class="avatar"></div>
        <div class="chat-transcript-username">
        chatbbcodeuser</div>
        <div class="chat-transcript-datetime">
        <a href="/chat/c/-/#{chat_channel.id}/#{msg1.id}" title="#{msg1.created_at.iso8601}"></a></div>
        </div>
        <div class="chat-transcript-messages">
        <p>this is the first message</p></div>
        </div>
        <div class="chat-transcript chat-transcript-chained" data-message-id="#{msg2.id}" data-username="otherbbcodeuser" data-datetime="#{msg2.created_at.iso8601}" data-chained="true" data-channel-id="#{chat_channel.id}">
        <div class="chat-transcript-user">
        <div class="chat-transcript-user-avatar">
        <img alt="" width="24" height="24" src="#{avatar_src2}" class="avatar"></div>
        <div class="chat-transcript-username">
        otherbbcodeuser</div>
        <div class="chat-transcript-datetime">
        <a href="/chat/c/-/#{chat_channel.id}/#{msg2.id}" title="#{msg2.created_at.iso8601}"></a></div>
        </div>
        <div class="chat-transcript-messages">
        <p>and another cool one</p></div>
        </div>
      COOKED
    end

    it "supports strikethrough rule" do
      cooked = described_class.cook("~~test~~")

      expect(cooked).to eq("<p><s>test</s></p>")
    end

    it "supports emphasis rule" do
      cooked = described_class.cook("**bold**")

      expect(cooked).to eq("<p><strong>bold</strong></p>")
    end

    it "supports link markdown rule" do
      chat_message = Fabricate(:chat_message, message: "[test link](https://www.example.com)")

      expect(chat_message.cooked).to eq(
        "<p><a href=\"https://www.example.com\" rel=\"noopener nofollow ugc\">test link</a></p>",
      )
    end

    it "supports table markdown plugin" do
      cooked = described_class.cook(<<~RAW)
      | Command | Description |
      | --- | --- |
      | git status | List all new or modified files |
      RAW

      expected = <<~COOKED
      <div class="md-table">
      <table>
      <thead>
      <tr>
      <th>Command</th>
      <th>Description</th>
      </tr>
      </thead>
      <tbody>
      <tr>
      <td>git status</td>
      <td>List all new or modified files</td>
      </tr>
      </tbody>
      </table>
      </div>
      COOKED

      expect(cooked).to eq(expected.chomp)
    end

    it "supports onebox markdown plugin" do
      cooked = described_class.cook("https://www.example.com")

      expect(cooked).to eq(
        "<p><a href=\"https://www.example.com\" class=\"onebox\" target=\"_blank\" rel=\"noopener nofollow ugc\">https://www.example.com</a></p>",
      )
    end

    it "ignores max_oneboxes_per_post" do
      SiteSetting.max_oneboxes_per_post = 0

      cooked = described_class.cook("https://www.example.com")

      expect(cooked).to eq(
        "<p><a href=\"https://www.example.com\" class=\"onebox\" target=\"_blank\" rel=\"noopener nofollow ugc\">https://www.example.com</a></p>",
      )
    end

    it "supports emoji plugin" do
      cooked = described_class.cook(":grin:")

      expect(cooked).to eq(
        "<p><img src=\"/images/emoji/twitter/grin.png?v=#{Emoji::EMOJI_VERSION}\" title=\":grin:\" class=\"emoji only-emoji\" alt=\":grin:\" loading=\"lazy\" width=\"20\" height=\"20\"></p>",
      )
    end

    it "supports mentions plugin" do
      cooked = described_class.cook("@mention")

      expect(cooked).to eq("<p><span class=\"mention\">@mention</span></p>")
    end

    it "supports hashtag autocomplete" do
      SiteSetting.chat_enabled = true

      category = Fabricate(:category)
      user = Fabricate(:user)

      cooked = described_class.cook("##{category.slug}", user_id: user.id)

      expect(cooked).to have_tag(
        "a",
        with: {
          class: "hashtag-cooked",
          href: category.url,
          "data-type": "category",
          "data-slug": category.slug,
          "data-id": category.id,
        },
      ) do
        with_tag("span", with: { class: "hashtag-icon-placeholder" })
      end
    end

    it "supports censored plugin" do
      watched_word = Fabricate(:watched_word, action: WatchedWord.actions[:censor])

      cooked = described_class.cook(watched_word.word)

      expect(cooked).to eq("<p>■■■■■</p>")
    end

    it "includes links in pretty text excerpt if the raw message is a single link and the PrettyText excerpt is blank" do
      message =
        Fabricate.build(
          :chat_message,
          message: "https://twitter.com/EffinBirds/status/1518743508378697729",
        )
      expect(message.build_excerpt).to eq(
        "https://twitter.com/EffinBirds/status/1518743508378697729",
      )
      message =
        Fabricate.build(
          :chat_message,
          message: "https://twitter.com/EffinBirds/status/1518743508378697729",
          cooked: <<~COOKED,
          <aside class=\"onebox twitterstatus\" data-onebox-src=\"https://twitter.com/EffinBirds/status/1518743508378697729\">\n  <header class=\"source\">\n\n      <a href=\"https://twitter.com/EffinBirds/status/1518743508378697729\" target=\"_blank\" rel=\"nofollow ugc noopener\">twitter.com</a>\n  </header>\n\n  <article class=\"onebox-body\">\n    \n<h4><a href=\"https://twitter.com/EffinBirds/status/1518743508378697729\" target=\"_blank\" rel=\"nofollow ugc noopener\">Effin' Birds</a></h4>\n<div class=\"twitter-screen-name\"><a href=\"https://twitter.com/EffinBirds/status/1518743508378697729\" target=\"_blank\" rel=\"nofollow ugc noopener\">@EffinBirds</a></div>\n\n<div class=\"tweet\">\n  <span class=\"tweet-description\">https://t.co/LjlqMm9lck</span>\n</div>\n\n<div class=\"date\">\n  <a href=\"https://twitter.com/EffinBirds/status/1518743508378697729\" class=\"timestamp\" target=\"_blank\" rel=\"nofollow ugc noopener\">5:07 PM - 25 Apr 2022</a>\n\n    <span class=\"like\">\n      <svg viewbox=\"0 0 512 512\" width=\"14px\" height=\"16px\" aria-hidden=\"true\">\n        <path d=\"M462.3 62.6C407.5 15.9 326 24.3 275.7 76.2L256 96.5l-19.7-20.3C186.1 24.3 104.5 15.9 49.7 62.6c-62.8 53.6-66.1 149.8-9.9 207.9l193.5 199.8c12.5 12.9 32.8 12.9 45.3 0l193.5-199.8c56.3-58.1 53-154.3-9.8-207.9z\"></path>\n      </svg>\n      2.5K\n    </span>\n\n    <span class=\"retweet\">\n      <svg viewbox=\"0 0 640 512\" width=\"14px\" height=\"16px\" aria-hidden=\"true\">\n        <path d=\"M629.657 343.598L528.971 444.284c-9.373 9.372-24.568 9.372-33.941 0L394.343 343.598c-9.373-9.373-9.373-24.569 0-33.941l10.823-10.823c9.562-9.562 25.133-9.34 34.419.492L480 342.118V160H292.451a24.005 24.005 0 0 1-16.971-7.029l-16-16C244.361 121.851 255.069 96 276.451 96H520c13.255 0 24 10.745 24 24v222.118l40.416-42.792c9.285-9.831 24.856-10.054 34.419-.492l10.823 10.823c9.372 9.372 9.372 24.569-.001 33.941zm-265.138 15.431A23.999 23.999 0 0 0 347.548 352H160V169.881l40.416 42.792c9.286 9.831 24.856 10.054 34.419.491l10.822-10.822c9.373-9.373 9.373-24.569 0-33.941L144.971 67.716c-9.373-9.373-24.569-9.373-33.941 0L10.343 168.402c-9.373 9.373-9.373 24.569 0 33.941l10.822 10.822c9.562 9.562 25.133 9.34 34.419-.491L96 169.881V392c0 13.255 10.745 24 24 24h243.549c21.382 0 32.09-25.851 16.971-40.971l-16.001-16z\"></path>\n      </svg>\n      499\n    </span>\n</div>\n\n  </article>\n\n  <div class=\"onebox-metadata\">\n    \n    \n  </div>\n\n  <div style=\"clear: both\"></div>\n</aside>\n
        COOKED
        )
      expect(message.build_excerpt).to eq(
        "https://twitter.com/EffinBirds/status/1518743508378697729",
      )
    end

    it "excerpts upload file name if message is empty" do
      gif =
        Fabricate(:upload, original_filename: "cat.gif", width: 400, height: 300, extension: "gif")
      message = Fabricate(:chat_message, message: "", uploads: [gif])

      expect(message.build_excerpt).to eq "cat.gif"
    end

    it "escapes upload filenames in excerpts" do
      upload = Fabricate(:upload, original_filename: "<svg onload=alert(1)>.png")
      message = Fabricate(:chat_message, message: "", uploads: [upload])

      expect(message.build_excerpt).to eq "&lt;svg onload=alert(1)&gt;.png"
    end

    it "bounds escaped upload filenames before saving excerpts" do
      upload = Fabricate(:upload, original_filename: "#{"&" * 250}.png")
      message = Fabricate(:chat_message, message: "", cooked: "", uploads: [upload])
      excerpt = message.build_excerpt

      message.update!(excerpt:)

      expect(excerpt.length).to be <= 1000
      expect(excerpt).to eq("&amp;" * described_class::EXCERPT_LENGTH)
      expect(message.reload.excerpt).to eq(excerpt)
    end

    it "escapes persisted upload filenames for display" do
      upload = Fabricate(:upload, original_filename: "<svg onload=alert(1)>.png")
      message = Fabricate(:chat_message, message: "", cooked: "", uploads: [upload])
      message.update!(excerpt: upload.original_filename)

      expect(message.excerpt_for_display).to eq "&lt;svg onload=alert(1)&gt;.png"
    end

    it "supports autolink with <>" do
      cooked = described_class.cook("<https://github.com/discourse/discourse-chat/pull/468>")

      expect(cooked).to eq(
        "<p><a href=\"https://github.com/discourse/discourse-chat/pull/468\" rel=\"noopener nofollow ugc\">https://github.com/discourse/discourse-chat/pull/468</a></p>",
      )
    end

    it "supports lists" do
      cooked = described_class.cook(<<~MSG)
      wow look it's a list

      * item 1
      * item 2
      MSG

      expect(cooked).to eq(<<~HTML.chomp)
      <p>wow look it's a list</p>
      <ul>
      <li>item 1</li>
      <li>item 2</li>
      </ul>
      HTML
    end

    it "supports inline emoji" do
      cooked = described_class.cook(":D")
      expect(cooked).to eq(<<~HTML.chomp)
      <p><img src="/images/emoji/twitter/smiley.png?v=#{Emoji::EMOJI_VERSION}" title=":smiley:" class="emoji only-emoji" alt=":smiley:" loading=\"lazy\" width=\"20\" height=\"20\"></p>
      HTML
    end

    it "supports emoji shortcuts" do
      cooked = described_class.cook("this is a replace test :P :|")
      expect(cooked).to eq(<<~HTML.chomp)
        <p>this is a replace test <img src="/images/emoji/twitter/stuck_out_tongue.png?v=#{Emoji::EMOJI_VERSION}" title=":stuck_out_tongue:" class="emoji" alt=":stuck_out_tongue:" loading=\"lazy\" width=\"20\" height=\"20\"> <img src="/images/emoji/twitter/expressionless.png?v=#{Emoji::EMOJI_VERSION}" title=":expressionless:" class="emoji" alt=":expressionless:" loading=\"lazy\" width=\"20\" height=\"20\"></p>
      HTML
    end

    it "supports spoilers" do
      if SiteSetting.respond_to?(:spoiler_enabled) && SiteSetting.spoiler_enabled
        cooked =
          described_class.cook("[spoiler]the planet of the apes was earth all along[/spoiler]")

        expect(cooked).to eq(
          "<div class=\"spoiler\">\n<p>the planet of the apes was earth all along</p>\n</div>",
        )
      end
    end

    context "when unicode usernames are enabled" do
      before { SiteSetting.unicode_usernames = true }

      it "cooks unicode mentions" do
        user = Fabricate(:unicode_user)
        cooked = described_class.cook("<h1>@#{user.username}</h1>")

        expect(cooked).to eq(
          "<p>&lt;h1&gt;<a class=\"mention\" href=\"/u/#{user.encoded_username(lower: true)}\">@#{user.username}</a>&lt;/h1&gt;</p>",
        )
      end
    end
  end

  describe ".to_markdown" do
    it "renders the message without uploads" do
      expect(message.to_markdown).to eq("hey friend, what's up?!")
    end

    it "renders the message with uploads" do
      image =
        Fabricate(
          :upload,
          original_filename: "test_image.jpg",
          width: 400,
          height: 300,
          extension: "jpg",
        )
      image2 =
        Fabricate(:upload, original_filename: "meme.jpg", width: 10, height: 10, extension: "jpg")
      message.uploads = [image, image2]
      expect(message.to_markdown).to eq(<<~MSG.chomp)
      hey friend, what's up?!

      ![test_image.jpg|400x300](#{image.short_url})
      ![meme.jpg|10x10](#{image2.short_url})
      MSG
    end
  end

  describe ".push_notification_excerpt" do
    it "truncates to 400 characters" do
      message = described_class.new(message: "Hello, World!" * 40)
      expect(message.push_notification_excerpt.size).to eq(400)
    end

    it "encodes emojis" do
      message = described_class.new(message: ":grinning:")
      expect(message.push_notification_excerpt).to eq("😀")
    end
  end

  describe "blocking duplicate messages" do
    let(:message) { "this is duplicate" }

    fab!(:chat_channel)
    fab!(:user)

    it "blocks duplicate messages" do
      Fabricate(:chat_message, message:, chat_channel:, user:)
      msg = described_class.new(message:, chat_channel:, user:)
      msg.valid?
      expect(msg.errors.full_messages).to include(I18n.t("chat.errors.duplicate_message"))
    end
  end

  describe "#destroy" do
    it "nullify messages with in_reply_to_id to this destroyed message" do
      message_1 = Fabricate(:chat_message)
      message_2 = Fabricate(:chat_message, in_reply_to_id: message_1.id)
      message_3 = Fabricate(:chat_message, in_reply_to_id: message_2.id)

      expect(message_2.in_reply_to_id).to eq(message_1.id)

      message_1.destroy!

      expect(message_2.reload.in_reply_to_id).to be_nil
      expect(message_3.reload.in_reply_to_id).to eq(message_2.id)
    end

    it "nullifies in_reply_to_id on replies of a trashed thread when the original is purged" do
      channel = Fabricate(:chat_channel, threading_enabled: true)
      original = Fabricate(:chat_message, chat_channel: channel)
      thread = Fabricate(:chat_thread, channel:, original_message: original)
      reply = Fabricate(:chat_message, chat_channel: channel, thread:, in_reply_to: original)
      thread.update!(last_message: reply)
      pinned = Fabricate(:chat_pinned_message, chat_channel: channel, chat_message: reply)
      original.trash!

      expect(thread.reload.last_message).to eq(reply)
      expect(pinned.reload.chat_message).to eq(reply)

      original.destroy!

      expect(Chat::Message.with_deleted.find(reply.id).in_reply_to_id).to be_nil
    end

    it "destroys chat_message_revisions" do
      message_1 = Fabricate(:chat_message)
      revision_1 = Fabricate(:chat_message_revision, chat_message: message_1)

      message_1.destroy!

      expect { revision_1.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "destroys chat_message_reactions" do
      message_1 = Fabricate(:chat_message)
      reaction_1 = Fabricate(:chat_message_reaction, chat_message: message_1)

      message_1.destroy!

      expect { reaction_1.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "destroys chat_mention" do
      message_1 = Fabricate(:chat_message)
      notification = Fabricate(:notification, notification_type: Notification.types[:chat_mention])
      mention_1 =
        Fabricate(:user_chat_mention, chat_message: message_1, notifications: [notification])

      message_1.reload.destroy!

      expect { mention_1.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect { notification.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "destroys chat_webhook_event" do
      message_1 = Fabricate(:chat_message)
      webhook_1 = Fabricate(:chat_webhook_event, chat_message: message_1)

      # Need to reload because chat_webhook_event instantiates the message
      # before the relationship is created
      message_1.reload.destroy!

      expect { webhook_1.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "destroys upload_references" do
      message_1 = Fabricate(:chat_message)
      upload_reference_1 = Fabricate(:upload_reference, target: message_1)
      _upload_1 = Fabricate(:upload)

      message_1.destroy!

      expect { upload_reference_1.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "destroys message_search_data" do
      message_1 = Fabricate(:chat_message)
      search_data_1 =
        Chat::MessageSearchData.create!(
          chat_message_id: message_1.id,
          search_data: "test search data",
          raw_data: "test",
        )

      message_1.destroy!

      expect { search_data_1.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    describe "bookmarks" do
      before { register_test_bookmarkable(Chat::MessageBookmarkable) }

      after { DiscoursePluginRegistry.reset_register!(:bookmarkables) }

      it "destroys bookmarks" do
        message_1 = Fabricate(:chat_message)
        bookmark_1 = Fabricate(:bookmark, bookmarkable: message_1)

        message_1.reload.destroy!

        expect { bookmark_1.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end
  end

  describe "#rebake!" do
    fab!(:chat_message)

    describe "hashtags" do
      fab!(:category)
      fab!(:group)
      fab!(:secure_category) { Fabricate(:private_category, group: group) }

      before do
        SiteSetting.chat_enabled = true
        SiteSetting.suppress_secured_categories_from_admin = true
      end

      it "keeps the same hashtags visible to the channel audience after rebake" do
        group.add(chat_message.user)
        private_channel = Fabricate(:category_channel, chatable: secure_category)
        private_channel.add(chat_message.user)
        private_message =
          Fabricate(:chat_message, chat_channel: private_channel, user: chat_message.user)

        update_message!(
          private_message,
          user: chat_message.user,
          text:
            "this is the message ##{category.slug} ##{secure_category.slug} ##{private_channel.slug}",
        )

        expect(private_message.reload.cooked).to include(secure_category.name)

        private_message.rebake!

        expect(private_message.reload.cooked).to include(secure_category.name)

        chat_message.chat_channel.add(chat_message.user)
        update_message!(
          chat_message,
          user: chat_message.user,
          text: "public channel ##{category.slug} ##{secure_category.slug}",
        )

        expect(chat_message.reload.cooked).to include(category.name)
        expect(chat_message.reload.cooked).not_to include(secure_category.name)
      end

      it "keeps restricted categories, hidden tags, and private channels raw in automated system messages to public channels" do
        SiteSetting.tagging_enabled = true
        hidden_tag = Fabricate(:tag, name: "internal-tag")
        Fabricate(:tag_group, permissions: { "staff" => 1 }, tags: [hidden_tag])
        private_channel = Fabricate(:category_channel, chatable: secure_category, slug: "team-chat")

        message =
          Chat::CreateMessage.call(
            guardian: Discourse.system_user.guardian,
            params: {
              chat_channel_id: chat_message.chat_channel.id,
              message:
                "Check ##{category.slug} ##{secure_category.slug} ##{hidden_tag.name} ##{private_channel.slug}",
            },
          ).message_instance

        expect(message.cooked).to include(category.name)
        expect(message.cooked).not_to include(
          secure_category.name,
          %(data-slug="#{hidden_tag.name}"),
          private_channel.name,
        )
      end

      it "resolves a restricted channel's own hashtag even when chat_allowed_groups requires trust level 1" do
        SiteSetting.chat_allowed_groups = [
          Group::AUTO_GROUPS[:admins],
          Group::AUTO_GROUPS[:moderators],
          Group::AUTO_GROUPS[:trust_level_1],
        ].join("|")
        other_group = Fabricate(:group)
        other_category = Fabricate(:private_category, group: other_group)
        private_channel = Fabricate(:category_channel, chatable: secure_category, slug: "team-chat")
        member =
          Fabricate(:user, trust_level: TrustLevel[1], groups: [group], refresh_auto_groups: true)
        private_channel.add(member)

        message =
          Chat::CreateMessage.call(
            guardian: member.guardian,
            params: {
              chat_channel_id: private_channel.id,
              message: "See ##{private_channel.slug}::channel and ##{other_category.slug}",
            },
          ).message_instance

        expect(message.cooked).to include(private_channel.name)
        expect(message.cooked).not_to include(other_category.name)
      end

      it "intersects participant permissions inside direct message channels" do
        admin = Fabricate(:admin)
        member = Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true)
        dm_channel = Fabricate(:direct_message_channel, users: [admin, member])

        message =
          Chat::CreateMessage.call(
            guardian: admin.guardian,
            params: {
              chat_channel_id: dm_channel.id,
              message: "DM check ##{category.slug} ##{secure_category.slug}",
            },
          ).message_instance

        expect(message.cooked).to include(category.name)
        expect(message.cooked).not_to include(secure_category.name)
      end
    end
  end

  describe "#upsert_mentions" do
    context "with direct mentions" do
      fab!(:user1, :user)
      fab!(:user2, :user)
      fab!(:user3, :user)
      fab!(:user4, :user)
      fab!(:message) do
        Fabricate(:chat_message, message: "Hey @#{user1.username} and @#{user2.username}")
      end
      let(:already_mentioned) { [user1.id, user2.id] }

      it "creates newly added mentions" do
        existing_mention_ids = message.chat_mentions.pluck(:id)
        message.message = message.message + " @#{user3.username} @#{user4.username} "
        message.cook

        message.upsert_mentions

        expect(message.user_mentions.pluck(:target_id)).to match_array(
          [user1.id, user2.id, user3.id, user4.id],
        )
        expect(message.user_mentions.pluck(:id)).to include(*existing_mention_ids) # existing mentions weren't recreated
      end

      it "drops removed mentions" do
        # user 2 is not mentioned anymore:
        message.message = "Hey @#{user1.username}"
        message.cook

        message.upsert_mentions

        expect(message.user_mentions.pluck(:target_id)).to contain_exactly(user1.id)
      end

      it "changes nothing if message mentions has not been changed" do
        existing_mention_ids = message.chat_mentions.pluck(:id)

        message.upsert_mentions

        expect(message.user_mentions.pluck(:target_id)).to match_array(already_mentioned)
        expect(message.user_mentions.pluck(:id)).to include(*existing_mention_ids) # the mentions weren't recreated
      end

      it "creates thread memberships for mentioned users when replying to a thread" do
        thread = Fabricate(:chat_thread)
        thread_message =
          Fabricate(
            :chat_message,
            chat_channel: thread.channel,
            thread: thread,
            message: "cc @#{user3.username} and @#{user4.username}",
          )

        thread_message.cook
        thread_message.upsert_mentions

        expect(thread.user_chat_thread_memberships.pluck(:user_id)).to include(user3.id, user4.id)
      end
    end

    context "with group mentions" do
      fab!(:group1) { Fabricate(:group, mentionable_level: Group::ALIAS_LEVELS[:everyone]) }
      fab!(:group2) { Fabricate(:group, mentionable_level: Group::ALIAS_LEVELS[:everyone]) }
      fab!(:group3) { Fabricate(:group, mentionable_level: Group::ALIAS_LEVELS[:everyone]) }
      fab!(:group4) { Fabricate(:group, mentionable_level: Group::ALIAS_LEVELS[:everyone]) }
      fab!(:message) do
        Fabricate(:chat_message, message: "Hey @#{group1.name} and @#{group2.name}")
      end
      let(:already_mentioned) { [group1.id, group2.id] }

      it "creates newly added mentions" do
        existing_mention_ids = message.chat_mentions.pluck(:id)
        message.message = message.message + " @#{group3.name} @#{group4.name} "
        message.cook

        message.upsert_mentions

        expect(message.group_mentions.pluck(:target_id)).to match_array(
          [group1.id, group2.id, group3.id, group4.id],
        )
        expect(message.group_mentions.pluck(:id)).to include(*existing_mention_ids) # existing mentions weren't recreated
      end

      it "drops removed mentions" do
        # group 2 is not mentioned anymore:
        message.message = "Hey @#{group1.name}"
        message.cook

        message.upsert_mentions

        expect(message.group_mentions.pluck(:target_id)).to contain_exactly(group1.id)
      end

      it "changes nothing if message mentions has not been changed" do
        existing_mention_ids = message.chat_mentions.pluck(:id)

        message.upsert_mentions

        expect(message.group_mentions.pluck(:target_id)).to match_array(already_mentioned)
        expect(message.group_mentions.pluck(:id)).to include(*existing_mention_ids) # the mentions weren't recreated
      end
    end

    context "with @here mentions" do
      fab!(:message) { Fabricate(:chat_message, message: "There are no mentions yet") }

      it "creates @here mention" do
        message.message = "Mentioning @here"
        message.cook

        message.upsert_mentions

        expect(message.here_mention).to be_present
      end

      it "creates only one mention even if @here present more than once in a message" do
        message.message = "Mentioning several times: @here @here @here"
        message.cook

        message.upsert_mentions

        expect(message.here_mention).to be_present
        expect(message.chat_mentions.count).to be(1)
      end

      it "drops @here mention when it's dropped from the message" do
        message.message = "Mentioning @here"
        message.cook
        message.upsert_mentions

        message.message = "No mentions now"
        message.cook

        message.upsert_mentions

        expect(message.here_mention).to be_blank
      end
    end

    context "with @all mentions" do
      fab!(:message) { Fabricate(:chat_message, message: "There are no mentions yet") }

      it "creates @all mention" do
        message.message = "Mentioning @all"
        message.cook

        message.upsert_mentions

        expect(message.all_mention).to be_present
      end

      it "creates only one mention even if @here present more than once in a message" do
        message.message = "Mentioning several times: @all @all @all"
        message.cook

        message.upsert_mentions

        expect(message.all_mention).to be_present
        expect(message.chat_mentions.count).to be(1)
      end

      it "drops @here mention when it's dropped from the message" do
        message.message = "Mentioning @all"
        message.cook
        message.upsert_mentions

        message.message = "No mentions now"
        message.cook

        message.upsert_mentions

        expect(message.all_mention).to be_blank
      end
    end
  end

  describe "#url" do
    it "returns message permalink" do
      expect(message.url).to eq("/chat/c/-/#{message.chat_channel_id}/#{message.id}")
    end

    it "returns message permalink when in thread" do
      thread = Fabricate(:chat_thread)
      first_message = thread.chat_messages.first
      expect(first_message.url).to eq(
        "/chat/c/-/#{first_message.chat_channel_id}/t/#{first_message.thread_id}/#{first_message.id}",
      )
    end
  end
end
