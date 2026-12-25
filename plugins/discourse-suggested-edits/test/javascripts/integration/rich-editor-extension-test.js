import { settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import {
  registerRichEditorExtension,
  resetRichEditorExtensions,
} from "discourse/lib/composer/rich-editor-extensions";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { setupRichEditor } from "discourse/tests/helpers/rich-editor-helper";
import { loadDiff } from "discourse/plugins/discourse-suggested-edits/discourse/lib/diff-hunks";
import buildRichEditorExtension from "discourse/plugins/discourse-suggested-edits/discourse/lib/rich-editor-extension";

const ORIGINAL = "Original post content here.";

module(
  "Integration | Lib | suggested-edits rich-editor-extension",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(async function () {
      this.originalRaw = ORIGINAL;
      await loadDiff();
      await resetRichEditorExtensions();
      registerRichEditorExtension(
        buildRichEditorExtension(() =>
          this.originalRaw
            ? { originalRaw: this.originalRaw, raw: this.originalRaw }
            : null
        )
      );
    });

    hooks.afterEach(function () {
      return resetRichEditorExtensions();
    });

    test("marks an existing suggestion as it opens and updates with each edit", async function (assert) {
      const [{ view }] = await setupRichEditor(
        assert,
        "Original post content here?"
      );
      assert
        .dom(".ProseMirror .suggested-edit-changed-text")
        .hasText("?", "the difference from the original is marked");

      const end = view.state.doc.content.size - 1;
      view.dispatch(view.state.tr.insertText(".", end - 1, end));
      await settled();
      assert
        .dom(".ProseMirror .suggested-edit-changed-block")
        .doesNotExist("restoring the original text clears the markers");

      view.dispatch(view.state.tr.insertText("!", end));
      await settled();
      assert
        .dom(".ProseMirror .suggested-edit-changed-block")
        .exists("the block is marked as changed immediately");
      assert
        .dom(".ProseMirror .suggested-edit-changed-text")
        .hasText("!", "only the inserted character is marked");
    });

    test("marks the right text after a mention", async function (assert) {
      this.originalRaw = "Hi @alice, original word.";
      await setupRichEditor(assert, "Hi @alice, updated word.");

      assert
        .dom(".ProseMirror .suggested-edit-changed-text")
        .hasText("updated");
    });

    test("marks nothing when no suggestion is being composed", async function (assert) {
      this.originalRaw = null;
      const [{ view }] = await setupRichEditor(assert, ORIGINAL);

      view.dispatch(view.state.tr.insertText("!", 1));
      await settled();

      assert.dom(".ProseMirror .suggested-edit-changed-block").doesNotExist();
    });

    test("only marks the block that was inserted, not the ones after it", async function (assert) {
      this.originalRaw = "First.\n\nSecond.\n\nThird.";
      await setupRichEditor(assert, "New.\n\nFirst.\n\nSecond.\n\nThird.");

      assert
        .dom(".ProseMirror .suggested-edit-changed-block")
        .exists({ count: 1 })
        .hasText("New.");
    });

    test("doesn't mark an image whose upload was resolved", async function (assert) {
      pretender.post("/uploads/lookup-urls", () =>
        response([
          { short_url: "upload://cat.png", url: "/images/transparent.png" },
        ])
      );
      this.originalRaw = "Text.\n\n![cat|10x10](upload://cat.png)";
      await setupRichEditor(assert, this.originalRaw);
      await waitFor(".ProseMirror img[src='/images/transparent.png']");

      assert.dom(".ProseMirror .suggested-edit-changed-block").doesNotExist();
    });

    module("source formatting", function () {
      const SOURCE = [
        "## Terms",
        "Some __bold__ words:",
        "- first  ",
        "- second",
        "",
        "",
        "Last paragraph.",
        "",
      ].join("\n");

      function insertAfter(view, text, inserted) {
        view.state.doc.descendants((node, pos) => {
          if (node.isText && node.text.includes(text)) {
            view.dispatch(
              view.state.tr.insertText(
                inserted,
                pos + node.text.indexOf(text) + text.length
              )
            );
            return false;
          }
        });
      }

      test("keeps it for everything but the edited line", async function (assert) {
        this.originalRaw = SOURCE;
        const [editor] = await setupRichEditor(assert, SOURCE);
        assert.strictEqual(editor.value, SOURCE, "nothing was edited yet");

        insertAfter(editor.view, "second", " item");
        await settled();
        assert.strictEqual(
          editor.value,
          SOURCE.replace("second", "second item")
        );
      });

      test("adds list items with the marker of the post", async function (assert) {
        this.originalRaw = SOURCE;
        const [editor] = await setupRichEditor(assert, SOURCE);
        const { view } = editor;
        const { list_item: item, paragraph } = view.state.schema.nodes;

        view.state.doc.descendants((node, pos) => {
          if (node.type.name === "bullet_list") {
            view.dispatch(
              view.state.tr.insert(
                pos + node.nodeSize - 1,
                item.create(
                  null,
                  paragraph.create(null, view.state.schema.text("third"))
                )
              )
            );
            return false;
          }
        });
        await settled();

        assert.strictEqual(
          editor.value,
          SOURCE.replace("- second\n", "- second\n- third\n")
        );
      });

      test("leaves other editors alone", async function (assert) {
        this.originalRaw = null;
        const [editor] = await setupRichEditor(assert, "- one\n- two");

        assert.strictEqual(editor.value, "* one\n* two");
      });
    });
  }
);
