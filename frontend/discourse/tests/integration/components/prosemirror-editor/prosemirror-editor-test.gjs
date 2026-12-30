import {
  clearRender,
  findAll,
  render,
  settled,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { cacheShortUploadUrl, resetCache } from "pretty-text/upload-short-url";
import { TextSelection } from "prosemirror-state";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenus from "discourse/float-kit/components/d-menus";
import {
  clearRichEditorExtensions,
  resetRichEditorExtensions,
} from "discourse/lib/composer/rich-editor-extensions";
import { withPluginApi } from "discourse/lib/plugin-api";
import ProsemirrorEditor from "discourse/static/prosemirror/components/prosemirror-editor";
import emoji from "discourse/static/prosemirror/extensions/emoji";
import grid from "discourse/static/prosemirror/extensions/grid";
import image from "discourse/static/prosemirror/extensions/image";
import trailingInlineSpace from "discourse/static/prosemirror/extensions/trailing-inline-space";
import trailingParagraph from "discourse/static/prosemirror/extensions/trailing-paragraph";
import uploadPlaceholder from "discourse/static/prosemirror/extensions/upload-placeholder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { testMarkdown } from "discourse/tests/helpers/rich-editor-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | ProsemirrorEditor", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(() => clearRichEditorExtensions());
  hooks.afterEach(() => {
    resetCache();
    resetRichEditorExtensions();
  });

  test("renders the editor", async function (assert) {
    await render(<template><ProsemirrorEditor /></template>);
    assert.dom(".ProseMirror").exists("it renders the ProseMirror editor");
  });

  test("sets the id on the editable element", async function (assert) {
    await render(<template><ProsemirrorEditor @id="my-editor" /></template>);
    assert.dom(".ProseMirror").hasAttribute("id", "my-editor");
  });

  test("names the editable element for assistive technology", async function (assert) {
    await render(
      <template><ProsemirrorEditor @placeholder="Write here" /></template>
    );
    assert
      .dom(".ProseMirror")
      .hasAttribute("role", "textbox")
      .hasAria("multiline", "true")
      .hasAria("label", "Write here");
  });

  test("enables autocorrect on the editable element", async function (assert) {
    await render(<template><ProsemirrorEditor /></template>);
    assert
      .dom(".ProseMirror")
      .hasAttribute(
        "autocorrect",
        "on",
        "enables autocorrect suggestions on mobile"
      );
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

  for (const staff of [true, false]) {
    test(`pasting an image when only staff can upload images (staff: ${staff})`, async function (assert) {
      this.currentUser.setProperties({ admin: false, moderator: staff });
      this.siteSettings.authorized_extensions = "txt";
      this.siteSettings.authorized_extensions_for_staff = "png";

      const extensions = [image];
      const uploads = [];
      const uploadFiles = (files) => {
        uploads.push(...files);
      };
      let view;
      const onSetup = (editor) => {
        view = editor.view;
      };

      await render(
        <template>
          <ProsemirrorEditor
            @extensions={{extensions}}
            @onSetup={{onSetup}}
            @uploadFiles={{uploadFiles}}
          />
        </template>
      );

      const src =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=";
      sinon
        .stub(window, "fetch")
        .withArgs(src)
        .resolves(new Response(new Blob(["image"], { type: "image/png" })));
      view.pasteHTML(`<img src="${src}">`);
      await waitUntil(() => uploads.length || view.state.doc.textContent);
      await settled();

      assert.deepEqual(
        uploads.map((file) => file.type),
        staff ? ["image/png"] : [],
        "only staff can upload the pasted image"
      );
      assert
        .dom(".ProseMirror")
        .hasText(
          staff ? "" : i18n("composer.image"),
          "only a disallowed image is replaced with a label"
        );
    });
  }

  test("auto-grids image filenames using generic placeholders", async function (assert) {
    withPluginApi((api) => {
      api.registerRichEditorExtension(grid);
      api.registerRichEditorExtension(image);
      api.registerRichEditorExtension(uploadPlaceholder);
    });

    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };

    await render(
      <template>
        <DMenus />
        <ProsemirrorEditor @onSetup={{handleSetup}} />
      </template>
    );

    const files = [1, 2, 3].map((number) => ({
      id: `image-${number}`,
      name: `IMG_${number}.HEIC`,
      data: new File(["image"], `IMG_${number}.HEIC`),
    }));

    files.forEach((file) => {
      textManipulation.placeholder.insert(file);
    });
    textManipulation.autoGridImages(files.map((file) => file.name));
    await settled();

    assert
      .dom(".composer-image-grid")
      .exists({ count: 1 }, "generic placeholders are wrapped immediately");
    assert
      .dom(".composer-image-grid .upload-placeholder.--file")
      .exists(
        { count: 3 },
        "all pending images use generic placeholders inside the grid"
      );
    const shortUrls = files.map((file, index) => {
      const shortUrl = `upload://heic-grid-${index}.jpeg`;
      const resolvedUrl = `/images/heic-grid-${index}.jpeg`;
      cacheShortUploadUrl(shortUrl, { url: resolvedUrl });
      textManipulation.placeholder.success(
        file,
        `![IMG_${index + 1}](${shortUrl})`
      );
      return shortUrl;
    });

    let replacementImage;
    textManipulation.view.state.doc.descendants((node) => {
      if (
        node.type.name === "image" &&
        node.attrs.originalSrc === shortUrls[0]
      ) {
        replacementImage = node;
        return false;
      }
    });
    assert.strictEqual(
      replacementImage?.attrs.src,
      "/images/heic-grid-0.jpeg",
      "the final image URL is resolved in the upload-success transaction"
    );

    await settled();

    assert
      .dom(".composer-image-grid")
      .exists({ count: 1 }, "the completed images preserve the grid");
    assert
      .dom(".composer-image-grid .composer-image-node")
      .exists({ count: 3 }, "all completed images are in the grid");
  });

  test("keeps controls available for multiple short grids", async function (assert) {
    withPluginApi((api) => {
      api.registerRichEditorExtension(grid);
      api.registerRichEditorExtension(image);
    });

    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };

    await render(
      <template>
        <DMenus />
        <ProsemirrorEditor @onSetup={{handleSetup}} />
      </template>
    );

    const { schema } = textManipulation.view.state;
    const emptyGrid = () => schema.nodes.grid.createAndFill();
    const separator = schema.nodes.paragraph.create(
      null,
      schema.text("Between grids")
    );
    textManipulation.view.dispatch(
      textManipulation.view.state.tr.replaceWith(
        0,
        textManipulation.view.state.doc.content.size,
        [emptyGrid(), separator, emptyGrid()]
      )
    );
    await settled();

    assert
      .dom(".composer-image-grid")
      .exists({ count: 2 }, "both short grids are rendered");
    assert
      .dom('[data-identifier^="composer-image-grid-mode-"]')
      .exists({ count: 2 }, "each grid keeps its mode toolbar");
    assert
      .dom('[data-identifier^="composer-image-grid-remove-"]')
      .exists({ count: 2 }, "each grid keeps its remove toolbar");
    assert
      .dom('[data-identifier^="composer-image-grid-"][role="none"]')
      .exists({ count: 4 }, "the persistent toolbars are not dialogs");

    const modeMenus = findAll('[data-identifier^="composer-image-grid-mode-"]');
    const removeMenus = findAll(
      '[data-identifier^="composer-image-grid-remove-"]'
    );
    const controlsDoNotOverlap = (modeMenu) => {
      const menuId = modeMenu.dataset.identifier.replace(
        "composer-image-grid-mode-",
        ""
      );
      const removeMenu = removeMenus.find(
        (menu) =>
          menu.dataset.identifier === `composer-image-grid-remove-${menuId}`
      );

      return (
        modeMenu.getBoundingClientRect().bottom <
        removeMenu.getBoundingClientRect().top
      );
    };

    await waitUntil(() => modeMenus.every(controlsDoNotOverlap), {
      timeout: 3000,
    });

    modeMenus.forEach((modeMenu) => {
      assert.true(
        controlsDoNotOverlap(modeMenu),
        "the controls do not overlap in a short grid"
      );
    });
  });

  test("renders the editor with minimum extensions", async function (assert) {
    const minimumExtensions = [
      { nodeSpec: { doc: { content: "inline*" }, text: { group: "inline" } } },
    ];

    await render(
      <template>
        <ProsemirrorEditor
          @extensions={{minimumExtensions}}
          @includeDefault={{false}}
        />
      </template>
    );

    assert.dom(".ProseMirror").exists("it renders the ProseMirror editor");
  });

  test("publishes markdown as adjusted by extensions", async function (assert) {
    withPluginApi((api) => {
      api.registerRichEditorExtension({
        transformMarkdown: () => (markdown) => `${markdown}!`,
      });
      api.registerRichEditorExtension({
        transformMarkdown: () => (markdown) => `${markdown}?`,
      });
    });
    let textManipulation;
    const handleSetup = (value) => {
      textManipulation = value;
    };
    const published = [];
    const handleChange = ({ target }) => published.push(target.value);

    await render(
      <template>
        <ProsemirrorEditor
          @change={{handleChange}}
          @onSetup={{handleSetup}}
          @value="one"
        />
      </template>
    );
    textManipulation.view.dispatch(
      textManipulation.view.state.tr.insertText("two ", 1)
    );

    assert.deepEqual(published, ["two one!?"]);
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

  test("installs each plugin returned by an async factory", async function (assert) {
    const pending = Promise.withResolvers();
    const extensions = [{ plugins: () => pending.promise }];

    await render(
      <template>
        <ProsemirrorEditor @extensions={{extensions}} @value="draft" />
      </template>
    );

    pending.resolve([
      { props: { attributes: { "data-first": "yes" } } },
      { props: { attributes: { "data-second": "yes" } } },
    ]);
    await settled();

    assert
      .dom(".ProseMirror")
      .hasAttribute("data-first", "yes", "the first plugin runs")
      .hasAttribute("data-second", "yes", "the second plugin runs")
      .hasText("draft", "the document is preserved");
  });

  test("ignores a plugin that loads after teardown", async function (assert) {
    const pending = Promise.withResolvers();
    const extensions = [{ plugins: () => pending.promise }];

    await render(
      <template><ProsemirrorEditor @extensions={{extensions}} /></template>
    );
    await clearRender();

    pending.resolve({
      state: {
        init() {
          assert.step("initialized");
        },
        apply() {},
      },
    });
    await settled();

    assert.verifySteps([], "the destroyed editor never initializes the plugin");
  });

  test("reports a rejected plugin without interrupting other plugins", async function (assert) {
    const error = new Error("Failed to load plugin");
    const extensions = [
      {
        plugins: [
          () => Promise.reject(error),
          async () => [],
          async () => ({ props: { attributes: { "data-ready": "yes" } } }),
        ],
      },
    ];
    const errors = [];
    const collect = (event) => errors.push(event.detail.error);
    document.addEventListener("discourse-error", collect);
    try {
      await render(
        <template><ProsemirrorEditor @extensions={{extensions}} /></template>
      );
      assert.deepEqual(errors, [error], "reports only the failed factory");
      assert
        .dom(".ProseMirror")
        .hasAttribute("data-ready", "yes", "the remaining plugin runs");
    } finally {
      document.removeEventListener("discourse-error", collect);
    }
  });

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
});
