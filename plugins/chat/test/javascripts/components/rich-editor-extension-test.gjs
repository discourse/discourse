import { getOwner } from "@ember/owner";
import { settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import {
  registerRichEditorExtension,
  resetRichEditorExtensions,
} from "discourse/lib/composer/rich-editor-extensions";
import { generateCookFunction } from "discourse/lib/text";
import toMarkdown from "discourse/lib/to-markdown";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { setupRichEditor } from "discourse/tests/helpers/rich-editor-helper";
import richEditorExtension from "discourse/plugins/chat/lib/rich-editor-extension";

module(
  "Integration | Component | prosemirror-editor - chat transcript extension",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(async function () {
      this.siteSettings.chat_enabled = true;

      // This is necessary for the chat transcripts to work in JS, because this
      // is necessary for the markdown-it rule to run, this tells chat what
      // pretty text features and markdown rules are allowed in chat transcripts.
      const site = getOwner(this).lookup("service:site");
      site.set(
        "markdown_additional_options",
        JSON.parse(
          '{"chat":{"limited_pretty_text_features":["anchor","bbcode-block","bbcode-inline","code","category-hashtag","censored","chat-transcript","discourse-local-dates","emoji","emojiShortcuts","inlineEmoji","html-img","hashtag-autocomplete","mentions","unicodeUsernames","onebox","quotes","spoiler-alert","table","text-post-process","upload-protocol","watched-words","chat-html-inline"],"limited_pretty_text_markdown_rules":["autolink","list","backticks","newline","code","fence","image","table","linkify","link","strikethrough","blockquote","emphasis","replacements","escape"],"hashtag_configurations":{"topic-composer":["category","tag","channel"],"chat-composer":["channel","category","tag"]}}}'
        )
      );

      await resetRichEditorExtensions();
      registerRichEditorExtension(richEditorExtension);
    });

    test("converting a rendered transcript keeps the message and surrounding formatting", async function (assert) {
      const cook = await generateCookFunction();
      const html = cook(`**Before**

[chat quote="alice;101;2023-12-01T21:10:53Z"]
Hello **world**
[/chat]

*After*`);

      assert.true(
        html.includes('class="chat-transcript"'),
        "Chat rendered the transcript"
      );
      const markdown = await toMarkdown(html);
      assert.deepEqual(
        markdown.split("\n\n").map((paragraph) => paragraph.trim()),
        ["**Before**", "alice", "Hello **world**", "*After*"],
        "the converted selection keeps the author, message and both paragraphs"
      );
    });

    test("pasting partial transcript HTML keeps the selected content", async function (assert) {
      const [editor] = await setupRichEditor(assert, "");
      editor.view.pasteHTML(
        '<p>Before</p><div class="chat-transcript"><div class="chat-transcript-messages"><p>Hello <strong>world</strong></p></div></div><p>After</p>'
      );
      await settled();

      assert.strictEqual(
        editor.value,
        "Before\n\nHello **world**\n\nAfter",
        "a partial transcript becomes editable content"
      );
    });

    test("single message from single user transcript", async function (assert) {
      const singleMessageSingleUserMarkdown = `[chat quote="hunter;29856;2025-03-20T07:13:04Z" channel="design gems :tada:" channelId=95]
haha **ok** _cool_
[/chat]
`;
      const [{ value }] = await setupRichEditor(
        assert,
        singleMessageSingleUserMarkdown
      );
      const rootElement = document.querySelector(
        ".ProseMirror .chat-transcript"
      );
      assert
        .dom(".chat-transcript-messages", rootElement)
        .hasHtml("<p>haha <strong>ok</strong> <em>cool</em></p>");
      assert
        .dom(".chat-transcript-user .chat-transcript-username", rootElement)
        .hasText("hunter");
      assert
        .dom(".chat-transcript-user .chat-transcript-datetime", rootElement)
        .exists();
      assert
        .dom(".chat-transcript-group__channel", rootElement)
        .hasText("design gems")
        .hasAttribute("href", "/chat/c/-/95");
      assert.dom(".chat-transcript-group__channel img[title='tada']").exists();

      assert.strictEqual(value, singleMessageSingleUserMarkdown);
    });

    test("keeps only the text of pasted inline HTML chat can't show", async function (assert) {
      const chat =
        getOwner(this).lookup("service:site").markdown_additional_options.chat;
      const [editor] = await setupRichEditor(assert, "", {
        markdownOptions: {
          featuresOverride: chat.limited_pretty_text_features,
          markdownItRules: chat.limited_pretty_text_markdown_rules,
        },
      });

      editor.view.pasteHTML("<p>H<sub>2</sub>O is <abbr>wet</abbr></p>");
      await settled();

      assert.strictEqual(editor.value, "H2O is wet");
    });

    test("keeps the text of a lone pasted inline HTML element", async function (assert) {
      const chat =
        getOwner(this).lookup("service:site").markdown_additional_options.chat;
      const markdownOptions = {
        featuresOverride: chat.limited_pretty_text_features,
        markdownItRules: chat.limited_pretty_text_markdown_rules,
      };

      const [editor] = await setupRichEditor(assert, "", { markdownOptions });
      editor.view.pasteHTML("<p><sub>2</sub></p>");
      await settled();

      assert.strictEqual(editor.value, "2");
    });

    test("keeps pasted inline HTML chat can show", async function (assert) {
      const chat =
        getOwner(this).lookup("service:site").markdown_additional_options.chat;
      const markdownOptions = {
        featuresOverride: chat.limited_pretty_text_features,
        markdownItRules: chat.limited_pretty_text_markdown_rules,
      };

      const [editor] = await setupRichEditor(assert, "", { markdownOptions });
      editor.view.pasteHTML(
        "<p>press <kbd>Ctrl</kbd> to <mark>go</mark> now</p>"
      );
      await settled();
      assert.strictEqual(
        editor.value,
        "press <kbd>Ctrl</kbd> to <mark>go</mark> now"
      );
    });

    test("keeps inline HTML chat can show in pasted text", async function (assert) {
      const chat =
        getOwner(this).lookup("service:site").markdown_additional_options.chat;
      const [editor] = await setupRichEditor(assert, "", {
        markdownOptions: {
          featuresOverride: chat.limited_pretty_text_features,
          markdownItRules: chat.limited_pretty_text_markdown_rules,
        },
      });
      editor.view.pasteText("press <kbd>Ctrl</kbd> to <mark>go</mark> now");
      await settled();
      assert.strictEqual(
        editor.value,
        "press <kbd>Ctrl</kbd> to <mark>go</mark> now"
      );
    });

    test("keeps typed inline HTML as text in chat", async function (assert) {
      const chat =
        getOwner(this).lookup("service:site").markdown_additional_options.chat;
      const [editor] = await setupRichEditor(assert, "", {
        markdownOptions: {
          featuresOverride: chat.limited_pretty_text_features,
          markdownItRules: chat.limited_pretty_text_markdown_rules,
        },
      });
      const { view } = editor;

      view.dispatch(view.state.tr.insertText("x <sup"));
      const { from, to } = view.state.selection;
      const handled = view.someProp("handleTextInput", (f) =>
        f(view, from, to, ">")
      );
      if (!handled) {
        view.dispatch(view.state.tr.insertText(">"));
      }
      await settled();

      assert.strictEqual(editor.value, "x <sup>");
    });

    test("loads chat's inline HTML and transcripts with chat's markdown limits", async function (assert) {
      const chat =
        getOwner(this).lookup("service:site").markdown_additional_options.chat;
      const markdownOptions = {
        featuresOverride: chat.limited_pretty_text_features,
        markdownItRules: chat.limited_pretty_text_markdown_rules,
      };
      const markdown = `press <kbd>Ctrl</kbd> to <mark>continue</mark> now

[chat quote="hunter;29856;2025-03-20T07:13:04Z" channel="design gems" channelId=95]
haha **ok**
[/chat]
`;

      const [{ value }] = await setupRichEditor(assert, markdown, {
        markdownOptions,
      });

      assert.dom(".ProseMirror kbd").hasText("Ctrl");
      assert.dom(".ProseMirror mark").hasText("continue");
      assert.dom(".ProseMirror .chat-transcript").exists();
      assert.strictEqual(value, markdown);
    });

    test("escapes HTML in transcript usernames", async function (assert) {
      const transcriptWithHtmlUsername = `[chat quote="<b>marker</b>;29856;2025-03-20T07:13:04Z"]
haha
[/chat]
`;
      await setupRichEditor(assert, transcriptWithHtmlUsername);

      const rootElement = document.querySelector(
        ".ProseMirror .chat-transcript"
      );
      assert
        .dom(".chat-transcript-user .chat-transcript-username", rootElement)
        .hasText("<b>marker</b>", "renders transcript username markup as text");
      assert
        .dom(".chat-transcript-user .chat-transcript-username b", rootElement)
        .doesNotExist("does not render markup from transcript usernames");
    });

    test("multiple messages from multiple different users", async function (assert) {
      const multiMessagesMultiUserMarkdown = `[chat quote="martin;29853;2025-03-20T07:12:55Z" channel="design gems :tada:" channelId=95 multiQuote=true chained=true]
test
[/chat]
[chat quote="hunter;29856;2025-03-20T07:13:04Z" chained=true]
haha **ok** _cool_
[/chat]
`;
      const [{ value }] = await setupRichEditor(
        assert,
        multiMessagesMultiUserMarkdown
      );

      assert.dom(".chat-transcript").exists({ count: 2 });
      assert.dom(".chat-transcript-messages").exists({ count: 2 });
      assert.dom(".chat-transcript-user").exists({ count: 2 });
      assert
        .dom(".chat-transcript:nth-of-type(1)")
        .hasClass("chat-transcript-chained");
      assert.dom(".chat-transcript-group__header").exists({ count: 1 });
      assert
        .dom(".chat-transcript:nth-of-type(1) .chat-transcript-group__channel")
        .hasText("design gems");
      assert.dom(".chat-transcript-group__channel img[title='tada']").exists();

      let rootElement = document.querySelector(
        ".ProseMirror .chat-transcript:nth-of-type(1)"
      );
      assert
        .dom(".chat-transcript-messages", rootElement)
        .hasHtml("<p>test</p>");
      assert
        .dom(".chat-transcript-user .chat-transcript-username", rootElement)
        .hasText("martin");

      rootElement = document.querySelector(
        ".ProseMirror .chat-transcript:nth-of-type(2)"
      );
      assert
        .dom(".chat-transcript-messages", rootElement)
        .hasHtml("<p>haha <strong>ok</strong> <em>cool</em></p>");
      assert
        .dom(".chat-transcript-user .chat-transcript-username", rootElement)
        .hasText("hunter");

      assert.strictEqual(value, multiMessagesMultiUserMarkdown);
    });

    test("transcript named by an unlinked source", async function (assert) {
      const sourceMarkdown = `[chat quote="martin;1;2025-03-20T07:12:55Z" source="Weekly sync" sourceType=meeting chained=true]
test
[/chat]
[chat quote="hunter;2;2025-03-20T07:13:04Z" chained=true]
haha
[/chat]
`;
      const [{ value }] = await setupRichEditor(assert, sourceMarkdown);

      assert.dom(".chat-transcript-group__header").exists({ count: 1 });
      assert.dom("span.chat-transcript-group__channel").hasText("Weekly sync");
      assert.dom(".chat-transcript-group__label").hasText("Transcript");

      assert.strictEqual(value, sourceMarkdown);
    });

    test("messages in a thread", async function (assert) {
      const threadMessagesMarkdown = `[chat quote="martin;29854;2025-03-20T07:12:57Z" channel="design gems :tada:" channelId=95 multiQuote=true threadId=124 threadTitle="Some cool thread title"]
thread op message

[chat quote="martin;29857;2025-03-24T07:08:01Z"]
thread other message
[/chat]

[/chat]
`;
      const [{ value }] = await setupRichEditor(assert, threadMessagesMarkdown);
      assert.dom(".chat-transcript-group__channel").hasText("design gems");
      assert.dom(".chat-transcript-group__channel img[title='tada']").exists();
      assert
        .dom(".chat-transcript details")
        .doesNotExist("the thread is shown expanded");

      let rootElement = document.querySelector(
        ".ProseMirror .chat-transcript > .chat-transcript-thread"
      );
      assert
        .dom(
          ".chat-transcript-thread-header svg.d-icon-discourse-threads",
          rootElement
        )
        .exists();
      assert
        .dom(
          ".chat-transcript-thread-header .chat-transcript-thread-header__title",
          rootElement
        )
        .hasText("Some cool thread title");

      assert
        .dom(".chat-transcript-messages", rootElement)
        .hasHtml(
          "<p>thread op message</p>",
          "the thread op message is inside the thread element"
        );
      assert
        .dom(".chat-transcript-user .chat-transcript-username", rootElement)
        .hasText("martin");

      rootElement = document.querySelector(
        ".ProseMirror .chat-transcript > .chat-transcript"
      );
      assert
        .dom(".chat-transcript-messages", rootElement)
        .hasHtml(
          "<p>thread other message</p>",
          "the other thread messages are nested in the thread's transcript"
        );
      assert
        .dom(".chat-transcript-user .chat-transcript-username", rootElement)
        .hasText("martin");

      assert.strictEqual(value, threadMessagesMarkdown);
    });
  }
);
