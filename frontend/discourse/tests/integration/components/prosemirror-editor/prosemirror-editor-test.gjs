import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import {
  clearRichEditorExtensions,
  resetRichEditorExtensions,
} from "discourse/lib/composer/rich-editor-extensions";
import { withPluginApi } from "discourse/lib/plugin-api";
import ProsemirrorEditor from "discourse/static/prosemirror/components/prosemirror-editor";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { testMarkdown } from "discourse/tests/helpers/rich-editor-helper";

module("Integration | Component | ProsemirrorEditor", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(() => clearRichEditorExtensions());
  hooks.afterEach(() => resetRichEditorExtensions());

  test("renders the editor", async function (assert) {
    await render(<template><ProsemirrorEditor /></template>);
    assert.dom(".ProseMirror").exists("it renders the ProseMirror editor");
  });

  test("renders the editor with a null initial value", async function (assert) {
    await render(<template><ProsemirrorEditor @value={{null}} /></template>);
    assert.dom(".ProseMirror").exists("it renders the ProseMirror editor");
  });

  test("renders the editor with a markdown initial value", async function (assert) {
    await render(
      <template>
        <ProsemirrorEditor
          @value="the **chickens** have come home to roost _bobby boucher_!"
        />
      </template>
    );
    assert.dom(".ProseMirror").exists("it renders the ProseMirror editor");
    assert
      .dom(".ProseMirror em")
      .exists("it renders the italic markdown as HTML");
    assert
      .dom(".ProseMirror strong")
      .exists("it renders the strong markdown as HTML");
  });

  test("renders the editor with minimum extensions", async function (assert) {
    const minimumExtensions = [
      { nodeSpec: { doc: { content: "inline*" }, text: { group: "inline" } } },
    ];

    await render(
      <template>
        <ProsemirrorEditor
          @includeDefault={{false}}
          @extensions={{minimumExtensions}}
        />
      </template>
    );

    assert.dom(".ProseMirror").exists("it renders the ProseMirror editor");
  });

  test("supports registered nodeSpec/parser/serializer", async function (assert) {
    withPluginApi((api) => {
      // Multiple parsers can be registered for the same node type
      api.registerRichEditorExtension({
        parse: { wrap_open() {}, wrap_close() {} },
      });

      api.registerRichEditorExtension({
        nodeSpec: {
          marquee: {
            content: "block*",
            group: "block",
            parseDOM: [{ tag: "marquee" }],
            toDOM: () => ["marquee", 0],
          },
        },
        parse: {
          wrap_open(state, token) {
            if (token.attrGet("data-wrap") === "marquee") {
              state.openNode(state.schema.nodes.marquee);
              return true;
            }
          },
          wrap_close(state) {
            if (state.top().type.name === "marquee") {
              state.closeNode();
              return true;
            }
          },
        },
        serializeNode: {
          marquee(state, node) {
            state.write("[wrap=marquee]\n");
            state.renderContent(node);
            state.write("[/wrap]\n\n");
          },
        },
      });

      api.registerRichEditorExtension({
        parse: { wrap_open() {}, wrap_close() {} },
      });
    });

    await testMarkdown(
      assert,
      "[wrap=marquee]\nHello\n[wrap=marquee]\nWorld\n[/wrap]\nInner\n[/wrap]\n\nText",
      "<marquee><p>Hello</p><marquee><p>World</p></marquee><p>Inner</p></marquee><p>Text</p>",
      "[wrap=marquee]\nHello\n\n[wrap=marquee]\nWorld\n\n[/wrap]\n\nInner\n\n[/wrap]\n\nText"
    );
  });

  test("supports registered markSpec/parser/serializer", async function (assert) {
    withPluginApi((api) => {
      api.registerRichEditorExtension({
        // just for testing purpose - our actual hashtag is a node, not a mark
        markSpec: {
          hashtag: {
            parseDOM: [{ tag: "span.hashtag-raw" }],
            toDOM: () => ["span", { class: "hashtag-raw" }],
          },
        },
        parse: {
          span_open(state, token, tokens, i) {
            if (token.attrGet("class") === "hashtag-raw") {
              // Remove the # from the content
              tokens[i + 1].content = tokens[i + 1].content.slice(1);
              state.openMark(state.schema.marks.hashtag.create());
              return true;
            }
          },
          span_close(state) {
            state.closeMark(state.schema.marks.hashtag);
          },
        },
        serializeMark: { hashtag: { open: "#", close: "" } },
      });
    });

    await testMarkdown(
      assert,
      "Hello #tag #test",
      '<p>Hello <span class="hashtag-raw">tag</span> <span class="hashtag-raw">test</span></p>',
      "Hello #tag #test"
    );
  });

  test("supports registered nodeViews", async function (assert) {
    const state = {};

    withPluginApi((api) => {
      api.registerRichEditorExtension({
        nodeViews: {
          paragraph: class CustomNodeView {
            constructor() {
              this.dom = document.createElement("p");
              this.dom.className = "custom-p";

              state.updated = true;
            }
          },
        },
      });
    });

    await render(<template><ProsemirrorEditor /></template>);

    assert.true(
      state.updated,
      "it calls the update method of the custom node view"
    );

    assert.dom(".custom-p").exists("it renders the custom node view for p");
  });

  test("supports registered plugins with array, object or function", async function (assert) {
    const state = {};

    withPluginApi((api) => {
      // plugins can be an array
      api.registerRichEditorExtension({
        plugins: [
          {
            view() {
              state.plugin1 = true;
              return {};
            },
          },
        ],
      });

      // or the plugin object itself
      api.registerRichEditorExtension({
        plugins: {
          view() {
            state.plugin2 = true;
            return {};
          },
        },
      });

      // or a function that returns the plugin object
      api.registerRichEditorExtension({
        plugins: ({ pmState: { Plugin } }) =>
          new Plugin({
            view() {
              state.plugin3 = true;
              return {};
            },
          }),
      });
    });

    await render(<template><ProsemirrorEditor /></template>);

    assert.true(state.plugin1, "plugin1's view fn was called");
    assert.true(state.plugin2, "plugin2's view fn was called");
    assert.true(state.plugin3, "plugin3's view fn was called");
  });
<<<<<<< refs/backport/target
=======

  test("applySurround keeps a markdown fallback inline", async function (assert) {
    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };

    await render(
      <template>
        <ProsemirrorEditor @onSetup={{handleSetup}} @value="hello world" />
      </template>
    );

    const { view } = textManipulation;
    view.dispatch(
      view.state.tr.setSelection(TextSelection.create(view.state.doc, 7, 12))
    );
    textManipulation.applySurround(
      textManipulation.getSelected(),
      "`",
      "`",
      "code_text"
    );

    assert.strictEqual(view.state.doc.childCount, 1, "no paragraph is split");
    assert.strictEqual(
      textManipulation.convertToMarkdown(view.state.doc),
      "hello `world`"
    );
  });

  test("emojiSelected replaces a partial term followed by more text", async function (assert) {
    withPluginApi((api) => api.registerRichEditorExtension(emoji));

    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };

    await render(
      <template>
        <ProsemirrorEditor @onSetup={{handleSetup}} @value="hi :gri there" />
      </template>
    );

    const { view } = textManipulation;
    view.dispatch(
      view.state.tr.setSelection(TextSelection.create(view.state.doc, 8))
    );
    textManipulation.emojiSelected("grinning");

    const markdown = textManipulation.convertToMarkdown(view.state.doc);
    assert.false(markdown.includes(":gri "), "the partial term is replaced");
    assert.true(markdown.startsWith("hi :grinning:"));
  });

  test("emojiSelected replaces a partial term right after an underscore", async function (assert) {
    withPluginApi((api) => api.registerRichEditorExtension(emoji));

    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };

    await render(
      <template>
        <ProsemirrorEditor @onSetup={{handleSetup}} @value="foo\_:gri" />
      </template>
    );

    const { view } = textManipulation;
    view.dispatch(
      view.state.tr.setSelection(TextSelection.create(view.state.doc, 9))
    );
    textManipulation.emojiSelected("grinning");

    const paragraph = view.state.doc.firstChild;
    assert.strictEqual(
      paragraph.textBetween(0, paragraph.content.size, "", "E"),
      "foo_E "
    );
  });

  test("@trailingParagraph={{false}} keeps the document as written", async function (assert) {
    withPluginApi((api) => api.registerRichEditorExtension(trailingParagraph));

    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };

    await render(
      <template>
        <ProsemirrorEditor
          @onSetup={{handleSetup}}
          @trailingParagraph={{false}}
          @value="> quoted"
        />
      </template>
    );
    textManipulation.view.dispatch(
      textManipulation.view.state.tr.insertText("!")
    );

    assert.strictEqual(
      textManipulation.view.state.doc.lastChild.type.name,
      "blockquote"
    );
  });

  test("Enter with a plain selection reaches the host keymap", async function (assert) {
    withPluginApi((api) =>
      api.registerRichEditorExtension(trailingInlineSpace)
    );

    let textManipulation;
    let entered = false;
    const handleSetup = (value) => {
      textManipulation = value;
    };
    const onEnter = () => {
      entered = true;
      return false;
    };

    await render(
      <template>
        <ProsemirrorEditor
          @keymap={{hash Enter=onEnter}}
          @onSetup={{handleSetup}}
          @value="hello world"
        />
      </template>
    );

    const { view } = textManipulation;
    view.dispatch(
      view.state.tr.setSelection(TextSelection.create(view.state.doc, 1, 6))
    );
    await triggerKeyEvent(".ProseMirror", "keydown", "Enter");

    assert.true(entered);
    assert.strictEqual(
      textManipulation.convertToMarkdown(view.state.doc),
      "hello world",
      "the host handler consumed the key"
    );
  });

  test("Enter replaces a selection that follows two spaces", async function (assert) {
    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };

    await render(
      <template><ProsemirrorEditor @onSetup={{handleSetup}} /></template>
    );

    const { view } = textManipulation;
    view.dispatch(view.state.tr.insertText("a  foo b", 1));
    view.dispatch(
      view.state.tr.setSelection(TextSelection.create(view.state.doc, 4, 7))
    );
    await triggerKeyEvent(".ProseMirror", "keydown", "Enter");

    assert.dom(".ProseMirror").doesNotIncludeText("foo");
    assert
      .dom(".ProseMirror br:not(.ProseMirror-trailingBreak)")
      .doesNotExist("the spaces before the selection stay as typed");
  });

  test("autocomplete reads no text from a leaf node after the caret", async function (assert) {
    withPluginApi((api) => api.registerRichEditorExtension(emoji));

    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };

    await render(
      <template>
        <ProsemirrorEditor @onSetup={{handleSetup}} @value="hi :smile:" />
      </template>
    );

    const { view, autocompleteHandler } = textManipulation;
    view.dispatch(
      view.state.tr.setSelection(TextSelection.create(view.state.doc, 4))
    );

    assert.strictEqual(view.state.selection.$head.nodeAfter.type.name, "emoji");
    assert.strictEqual(
      autocompleteHandler.getValue()[autocompleteHandler.getCaretPosition()],
      undefined,
      "the term ends at the caret, so the menu stays open"
    );
  });

  test("falls back to markdown when reference expansion collapses links", async function (assert) {
    let alertOptions;
    this.owner.lookup("service:dialog").alert = (opts) => {
      alertOptions = opts;
    };

    let changed = false;
    const handleChange = () => {
      changed = true;
    };
    const toggleRichEditor = () => {};

    const value = `[a]: /u "${"x".repeat(9_998)}"\n[credit]: /credit\n\n${"[a] ".repeat(10)}\n\n[credit]\n\n[Writer][credit]`;

    await render(
      <template>
        <ProsemirrorEditor
          @change={{handleChange}}
          @toggleRichEditor={{toggleRichEditor}}
          @value={{value}}
        />
      </template>
    );

    assert.strictEqual(
      alertOptions?.didConfirm,
      toggleRichEditor,
      "alerts and switches back to markdown instead of losing collapsed reference destinations"
    );
    assert.false(changed, "does not overwrite the markdown draft");
  });
>>>>>>> refs/backport/source
});
