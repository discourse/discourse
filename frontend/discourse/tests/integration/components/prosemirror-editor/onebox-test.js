import { click, settled, waitFor } from "@ember/test-helpers";
import { setLocalCache } from "pretty-text/oneboxer-cache";
import { toggleMark } from "prosemirror-commands";
import { closeHistory, redo, redoDepth, undo } from "prosemirror-history";
import { EditorState, NodeSelection, TextSelection } from "prosemirror-state";
import { module, test } from "qunit";
import { buildEngine } from "discourse/static/markdown-it";
import codeBlock from "discourse/static/prosemirror/extensions/code-block";
import { oneboxPluginKey } from "discourse/static/prosemirror/extensions/onebox";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender from "discourse/tests/helpers/create-pretender";
import { setupRichEditor } from "discourse/tests/helpers/rich-editor-helper";

// Mocked by create-pretender for both /inline-onebox and /onebox.
const URL = "http://www.example.com/has-title.html";
const OTHER_URL = "http://www.example.com/no-title.html";
const ONEBOX_SCAN_WAIT_MS = 300;

function lastParagraphStart(doc) {
  let pos = null;
  doc.descendants((node, nodePos) => {
    if (node.type.name === "paragraph") {
      pos = nodePos + 1;
    }
  });
  return pos;
}

function waitForOneboxScan() {
  return new Promise((resolve) => setTimeout(resolve, ONEBOX_SCAN_WAIT_MS));
}

function moveCursorTo(view, pos) {
  view.dispatch(
    view.state.tr.setSelection(TextSelection.create(view.state.doc, pos))
  );
}

module(
  "Integration | Component | prosemirror-editor - onebox extension",
  function (hooks) {
    setupRenderingTest(hooks);

    function oneboxResponse() {
      return [
        200,
        { "Content-Type": "text/html" },
        '<aside class="onebox">Example</aside>',
      ];
    }

    async function typePastOnebox(assert, url = URL) {
      const [editor] = await setupRichEditor(assert, "x");
      const { view } = editor;
      view.dispatch(closeHistory(view.state.tr.insertText(url, 1, 2)));
      view.dom.dispatchEvent(
        new KeyboardEvent("keydown", {
          key: "Enter",
          keyCode: 13,
          shiftKey: true,
          bubbles: true,
        })
      );
      view.dispatch(closeHistory(view.state.tr.insertText("next")));
      assert.strictEqual(editor.value, `${url}\nnext`);
      assert.dom(".onebox-wrapper").doesNotExist();
      return editor;
    }

    test("Undo reaches the original text after a Shift+Enter onebox resolves", async function (assert) {
      const editor = await typePastOnebox(assert);
      const { view } = editor;
      // A slow preview can arrive after the typing history group has closed.
      view.dispatch(closeHistory(view.state.tr));
      await settled();
      assert.dom(".onebox-wrapper").exists();
      undo(view.state, view.dispatch);
      assert.strictEqual(editor.value, `${URL}\nnext`);
      assert.dom(".onebox-wrapper").doesNotExist();
      await settled();
      assert.dom(".ProseMirror .onebox-loading").doesNotExist();
      redo(view.state, view.dispatch);
      assert.dom(".onebox-wrapper").exists();
      assert.strictEqual(editor.value, `${URL}\nnext`);
      undo(view.state, view.dispatch);
      undo(view.state, view.dispatch);
      assert.strictEqual(editor.value, `${URL}\n`);
      undo(view.state, view.dispatch);
      assert.strictEqual(editor.value, "x");
    });

    test("Redo restores the next line when a Shift+Enter onebox resolves after Undo", async function (assert) {
      const editor = await typePastOnebox(assert);
      const { view } = editor;
      undo(view.state, view.dispatch);
      await settled();
      assert.dom(".onebox-wrapper").doesNotExist();
      assert.dom(".ProseMirror .onebox-loading").doesNotExist();
      assert.true(redo(view.state, view.dispatch));
      assert.dom(".onebox-wrapper").exists();
      assert.strictEqual(editor.value, `${URL}\nnext`);
      assert.strictEqual(
        view.state.tr.insertText("!").doc.lastChild.lastChild.textContent,
        "next!"
      );
      undo(view.state, view.dispatch);
      assert.strictEqual(
        editor.value,
        `${URL}\nnext`,
        "the deferred preview has its own undo step"
      );
      undo(view.state, view.dispatch);
      assert.strictEqual(editor.value, `${URL}\n`);
      undo(view.state, view.dispatch);
      assert.strictEqual(editor.value, "x");
    });

    for (const SelectionType of [NodeSelection, TextSelection]) {
      test(`copying only a card via ${SelectionType.name} pastes it as a standalone card`, async function (assert) {
        const editor = await typePastOnebox(assert);
        const { view } = editor;
        await settled();
        view.dispatch(
          view.state.tr.setSelection(SelectionType.create(view.state.doc, 1, 2))
        );
        const { dom, text } = view.serializeForClipboard(
          view.state.selection.content()
        );
        assert.strictEqual(text, URL);
        moveCursorTo(view, view.state.doc.content.size - 1);
        view.dispatch(view.state.tr.split(view.state.selection.from));
        view.dispatch(view.state.tr.insertText("/docs"));
        moveCursorTo(view, view.state.doc.content.size - 1 - "/docs".length);
        view.pasteHTML(dom.innerHTML);
        await settled();
        assert.strictEqual(editor.value, `${URL}\nnext\n\n${URL}\n\n/docs`);
      });
    }

    test("pasting a copied onebox over another replaces it", async function (assert) {
      const [editor] = await setupRichEditor(
        assert,
        `${URL}\n\n${OTHER_URL}\n\nend`
      );
      const { view } = editor;
      await settled();
      const select = (pos) =>
        view.dispatch(
          view.state.tr.setSelection(NodeSelection.create(view.state.doc, pos))
        );
      select(0);
      const { dom } = view.serializeForClipboard(
        view.state.selection.content()
      );
      select(1);
      view.pasteHTML(dom.innerHTML);
      await settled();

      assert.strictEqual(editor.value, `${URL}\n\n${URL}\n\nend`);
    });

    test("a pasted onebox keeps only its URL", async function (assert) {
      const [editor] = await setupRichEditor(assert, "");
      editor.view.pasteHTML(
        `<aside class="onebox" data-onebox-src="${URL}"><button>Open</button></aside>`
      );
      await settled();

      assert
        .dom(".ProseMirror button")
        .doesNotExist("the pasted markup is not rendered");
      assert.strictEqual(editor.value, URL);
    });

    test("typing after pasting a onebox continues after its URL", async function (assert) {
      const [editor] = await setupRichEditor(assert, "");
      const { view } = editor;
      view.pasteHTML(`<aside class="onebox" data-onebox-src="${URL}"></aside>`);
      view.dispatch(view.state.tr.insertText(" next"));

      assert.strictEqual(editor.value, `${URL} next`);
    });

    test("a onebox pasted in a quote stays separate from destination text", async function (assert) {
      const [editor] = await setupRichEditor(assert, "docs");
      moveCursorTo(editor.view, 5);
      editor.view.pasteHTML(
        `<aside class="quote"><blockquote><aside class="onebox" data-onebox-src="${URL}"></aside></blockquote></aside>`
      );
      await settled();

      assert.strictEqual(editor.value, `docs\n\n${URL}`);
    });

    test("a pasted onebox with a missing or malformed URL keeps its text", async function (assert) {
      const [editor] = await setupRichEditor(assert, "");
      editor.view.pasteHTML(
        `<aside class="onebox"><p>one</p></aside><aside class="onebox" data-onebox-src="not a url"><p>two</p></aside>`
      );

      assert.strictEqual(editor.value, "one\n\ntwo");
    });

    test("mixed selections keep card URLs separate from destination text", async function (assert) {
      const [editor] = await setupRichEditor(assert, "");
      const { view } = editor;
      const url = "https://example.com";
      pretender.get("/onebox", oneboxResponse);
      view.pasteHTML(
        `<p>intro<br><a href="${url}" data-markup="linkify">${url}</a><br>tail</p><p>/docs</p>`
      );
      await settled();
      assert.dom(".onebox-wrapper").exists();
      function copy(from, to) {
        const selection = TextSelection.create(view.state.doc, from, to);
        return view.serializeForClipboard(selection.content()).dom.innerHTML;
      }

      const endingWithCard = copy(1, 8);
      const startingWithCard = copy(7, 13);
      moveCursorTo(view, lastParagraphStart(view.state.doc));
      view.pasteHTML(endingWithCard);
      await settled();
      assert.strictEqual(
        editor.value,
        `intro\n${url}\ntail\n\nintro\n${url}\n\n/docs`
      );

      moveCursorTo(view, view.state.doc.content.size - 1);
      view.dispatch(view.state.tr.insertText(" See https://example.org/"));
      view.pasteHTML(startingWithCard);
      assert.true(
        editor.value.endsWith(`See https://example.org/\n\n${url}\ntail`),
        "the copied URL stays separate from the preceding link"
      );
      await settled();
    });

    test("formatting a card on a Shift+Enter line preserves the formatted URL", async function (assert) {
      const editor = await typePastOnebox(assert);
      const { view } = editor;
      await settled();
      view.dispatch(
        view.state.tr.setSelection(TextSelection.create(view.state.doc, 1, 2))
      );
      toggleMark(view.state.schema.marks.strong)(view.state, view.dispatch);
      view.dispatch(
        view.state.tr.insertText("!", view.state.doc.content.size - 1)
      );
      await settled();
      assert.dom(".onebox-wrapper").doesNotExist();
      assert.strictEqual(editor.value, `**${URL}**\nnext!`);
    });

    test("preview-only Redo keeps the line break before another link", async function (assert) {
      const editor = await typePastOnebox(assert);
      const { view } = editor;
      view.dispatch(view.state.tr.insertText(" see https://example.org today"));
      const original = editor.value;
      view.dispatch(closeHistory(view.state.tr));
      await settled();
      assert.dom(".onebox-wrapper").exists();

      undo(view.state, view.dispatch);
      redo(view.state, view.dispatch);
      assert.strictEqual(editor.value, original);
    });

    test("preview-only Undo and Redo preserve the caret in a later paragraph", async function (assert) {
      const [editor] = await setupRichEditor(assert, "x\n\nsecond\n\nthird");
      const { view } = editor;
      view.dispatch(closeHistory(view.state.tr.insertText(URL, 1, 2)));
      moveCursorTo(view, view.state.doc.content.size - 1);
      view.dispatch(closeHistory(view.state.tr));
      await settled();
      assert.dom(".onebox-wrapper").exists();

      undo(view.state, view.dispatch);
      redo(view.state, view.dispatch);
      assert.strictEqual(
        view.state.selection.from,
        view.state.doc.content.size - 1,
        "Redo keeps the caret at the end"
      );
      undo(view.state, view.dispatch);
      view.dispatch(view.state.tr.insertText("!"));
      assert.strictEqual(view.state.doc.lastChild.textContent, "third!");
    });

    test("typing above a loading preview has its own Undo and Redo", async function (assert) {
      const [editor] = await setupRichEditor(assert, "");
      const { view } = editor;
      view.pasteHTML(
        `<p>first<br><a href="${URL}" data-markup="linkify">${URL}</a><br>last</p>`
      );
      moveCursorTo(view, 6);
      view.dispatch(closeHistory(view.state.tr.insertText("!")));
      await settled();
      assert.dom(".onebox-wrapper").exists();

      undo(view.state, view.dispatch);
      assert.dom(".onebox-wrapper").doesNotExist();
      assert.strictEqual(editor.value, `first!\n${URL}\nlast`);
      undo(view.state, view.dispatch);
      assert.strictEqual(editor.value, `first\n${URL}\nlast`);
      redo(view.state, view.dispatch);
      redo(view.state, view.dispatch);
      assert.dom(".onebox-wrapper").exists();
      view.dispatch(view.state.tr.insertText("?"));
      assert.strictEqual(editor.value, `first!?\n${URL}\nlast`);
    });

    test("undoing an edit and then the preview restores the original Markdown", async function (assert) {
      const editor = await typePastOnebox(assert);
      const { view } = editor;
      await settled();
      const end = view.state.doc.content.size - 1;
      view.dispatch(view.state.tr.insertText("!", end));
      assert.strictEqual(editor.value, `${URL}\nnext!`);
      undo(view.state, view.dispatch);
      assert.dom(".onebox-wrapper").exists();
      undo(view.state, view.dispatch);
      assert.dom(".onebox-wrapper").doesNotExist();
      assert.strictEqual(editor.value, `${URL}\nnext`);
    });

    test("undoing one preview preserves the source around another rendered preview", async function (assert) {
      const [editor] = await setupRichEditor(assert, "");
      const { view } = editor;
      const second = Promise.withResolvers();
      pretender.get("/onebox", async (request) => {
        if (request.queryParams.url === OTHER_URL) {
          await second.promise;
        }
        return oneboxResponse();
      });
      view.pasteHTML(
        `<p><a href="${URL}" data-markup="linkify">${URL}</a><br>middle</p><p><a href="${OTHER_URL}" data-markup="linkify">${OTHER_URL}</a><br>tail</p>`
      );
      const source = `${URL}\nmiddle\n\n${OTHER_URL}\ntail`;
      assert.strictEqual(editor.value, source);
      try {
        await waitFor(".onebox-wrapper");
      } finally {
        second.resolve();
      }
      await settled();
      assert.dom(".onebox-wrapper").exists({ count: 2 });

      undo(view.state, view.dispatch);
      assert.dom(".onebox-wrapper").exists({ count: 1 });
      assert.strictEqual(editor.value, source);
    });

    test("Show preview retries a failed URL while Redo is available", async function (assert) {
      const [editor] = await setupRichEditor(assert, "x\n\nother", {
        withMenus: true,
      });
      const { view } = editor;
      pretender.get("/onebox", () => [404, {}, ""]);
      view.dispatch(closeHistory(view.state.tr.insertText(URL, 1, 2)));
      moveCursorTo(view, view.state.doc.content.size - 1);
      await settled();
      view.dispatch(closeHistory(view.state.tr.insertText("!")));
      undo(view.state, view.dispatch);
      moveCursorTo(view, 5);
      await settled();
      assert.true(redoDepth(view.state) > 0);
      pretender.get("/onebox", oneboxResponse);
      await click(".composer-link-toolbar__show-preview");
      assert.dom(".onebox-wrapper").exists();
      assert.strictEqual(redoDepth(view.state), 0);
      undo(view.state, view.dispatch);
      assert.dom(".onebox-wrapper").doesNotExist();
    });

    test("a deferred inline preview preserves a partially formatted URL", async function (assert) {
      const [editor] = await setupRichEditor(assert, "x");
      const { view } = editor;
      view.dispatch(
        closeHistory(view.state.tr.insertText("see " + URL + " ", 1, 2))
      );
      view.dispatch(closeHistory(view.state.tr.insertText("!")));
      undo(view.state, view.dispatch);
      await settled();
      const end = 5 + URL.length;
      view.dispatch(
        view.state.tr.addMark(
          end - 4,
          end,
          view.state.schema.marks.strong.create()
        )
      );
      await settled();
      view.dispatch(
        view.state.tr.insertText("!", view.state.doc.content.size - 1)
      );
      assert.true(
        view.state.doc.textContent.includes(URL),
        "keeps the whole URL"
      );
      assert.true(
        editor.value.includes("**html**"),
        "saves the formatted end of the URL"
      );
    });

    test("Undo restores a line card when its prefix is removed", async function (assert) {
      const url = "https://example.org";
      pretender.get("/onebox", oneboxResponse);
      const editor = await typePastOnebox(assert, url);
      const { view } = editor;
      await settled();
      view.dispatch(closeHistory(view.state.tr.insertText("see ", 1)));
      assert.dom(".onebox-wrapper").doesNotExist();
      undo(view.state, view.dispatch);
      assert.dom(".onebox-wrapper").exists();
      assert.strictEqual(editor.value, `${url}\nnext`);
      redo(view.state, view.dispatch);
      assert.strictEqual(editor.value, `see ${url}\nnext`);
    });

    test("undoing an inline preview preserves adjacent brackets in the draft", async function (assert) {
      const [editor] = await setupRichEditor(assert, "x");
      const { view } = editor;
      view.dispatch(
        closeHistory(view.state.tr.insertText(`see [${URL}] here`, 1, 2))
      );
      const original = editor.value;
      await settled();
      assert.dom("a.inline-onebox").exists();
      view.dispatch(closeHistory(view.state.tr.insertText("!")));
      assert.strictEqual(editor.value, original + "!");
      undo(view.state, view.dispatch);
      undo(view.state, view.dispatch);
      assert.dom("a.inline-onebox").doesNotExist();
      assert.strictEqual(view.state.doc.textContent, `see [${URL}] here`);
      assert.strictEqual(editor.value, original);
    });

    test("a formatted autolink cannot request a preview", async function (assert) {
      const [editor] = await setupRichEditor(assert, `**<${URL}>**`, {
        withMenus: true,
      });
      moveCursorTo(editor.view, 3);
      await settled();
      assert.dom(".composer-link-toolbar__edit").exists();
      assert.dom(".composer-link-toolbar__show-preview").doesNotExist();
    });

    test("a deferred onebox keeps newly typed text before the URL", async function (assert) {
      const editor = await typePastOnebox(assert);
      const { view } = editor;
      undo(view.state, view.dispatch);
      await settled();
      view.dispatch(
        view.state.tr.insert(1, view.state.schema.text("new text "))
      );
      await settled();
      assert.dom(".onebox-wrapper").doesNotExist();
      assert.true(view.state.doc.textContent.startsWith("new text "));
    });

    test("two deferred oneboxes in one paragraph preserve both cards and following text", async function (assert) {
      const [editor] = await setupRichEditor(assert, "");
      const { view } = editor;
      view.pasteHTML(
        `<p><a href="${URL}" data-markup="linkify">${URL}</a><br><a href="${OTHER_URL}" data-markup="linkify">${OTHER_URL}</a><br>tail</p>`
      );
      view.dispatch(closeHistory(view.state.tr.insertText("!")));
      undo(view.state, view.dispatch);
      await settled();
      assert.dom(".onebox-wrapper").doesNotExist();
      assert.true(redo(view.state, view.dispatch));
      await settled();
      assert.dom(".onebox-wrapper").exists({ count: 2 });
      view.dispatch(view.state.tr.insertText("?"));
      assert.strictEqual(editor.value, `${URL}\n${OTHER_URL}\ntail!?`);
    });

    // Oneboxes are parsed as links with "linkify" markup
    test("onebox can be omitted as a markdown-it feature", async function (assert) {
      const testUrl = "https://www.example.com";
      const cachedOneboxHtml = '<aside class="onebox">onebox</aside>';

      const cachedElement = document.createElement("div");
      cachedElement.innerHTML = cachedOneboxHtml;
      setLocalCache(testUrl, cachedElement);

      const markdownIt = buildEngine(null, ["onebox"]);
      const cookedHtml = markdownIt.cook(testUrl);

      assert.true(
        cookedHtml.includes(`<a href="${testUrl}">${testUrl}</a>`),
        "URL should render as plain link when onebox is omitted"
      );

      setLocalCache(testUrl, null);
    });

    test("respects max_oneboxes_per_post site setting", async function (assert) {
      this.siteSettings.max_oneboxes_per_post = 0;

      const [editor] = await setupRichEditor(assert, "a\n\nb");
      const { view } = editor;

      view.dispatch(view.state.tr.insertText(URL, 1, 2));
      moveCursorTo(view, lastParagraphStart(view.state.doc));
      await settled();

      assert.dom(".onebox-wrapper").doesNotExist("does not render a onebox");
      assert
        .dom("a.inline-onebox")
        .doesNotExist("does not render an inline onebox");
    });

    test("a late preview past the onebox limit adds no undo step", async function (assert) {
      this.siteSettings.max_oneboxes_per_post = 1;
      const [editor] = await setupRichEditor(assert, "");
      const { view } = editor;
      pretender.get("/onebox", (request) =>
        request.queryParams.url === OTHER_URL ? oneboxResponse() : [404, {}, ""]
      );
      view.pasteHTML(
        `<p>x</p><p><a href="${OTHER_URL}" data-markup="linkify">${OTHER_URL}</a><br>tail</p>`
      );
      assert.dom(".onebox-loading").exists("the lower URL is loading");
      const original = editor.value;
      view.dispatch(closeHistory(view.state.tr.insertText(URL, 1, 2)));
      await settled();

      undo(view.state, view.dispatch);
      assert.strictEqual(
        editor.value,
        original,
        "one Undo removes the earlier URL"
      );
    });

    test("each copy of a repeated onebox takes a slot", async function (assert) {
      this.siteSettings.max_oneboxes_per_post = 1;

      const [editor] = await setupRichEditor(assert, `${URL}\n\n${URL}\n\nb`);

      moveCursorTo(editor.view, lastParagraphStart(editor.view.state.doc));
      await settled();

      assert.dom(".onebox-wrapper").exists({ count: 1 });
      assert.dom(`a[href="${URL}"]`).hasText(URL);
    });

    test("demotes a onebox pushed past max_oneboxes_per_post by an earlier link", async function (assert) {
      this.siteSettings.max_oneboxes_per_post = 1;

      const [editor] = await setupRichEditor(assert, `a\n\n${OTHER_URL}\n\nb`);
      const { view } = editor;

      moveCursorTo(view, lastParagraphStart(view.state.doc));
      await settled();
      assert.dom(".onebox-wrapper").hasText("No title");

      const tr = view.state.tr.insertText(URL, 1, 2);
      tr.setSelection(TextSelection.atEnd(tr.doc));
      view.dispatch(tr);
      await settled();

      assert.dom(".onebox-wrapper").exists({ count: 1 });
      assert.dom(".onebox-wrapper").includesText("An interesting article");
      assert.dom(`a[href="${OTHER_URL}"]`).hasText(OTHER_URL);
      assert.strictEqual(editor.value, `${URL}\n\n${OTHER_URL}\n\nb`);
    });

    test("links that never cook to a onebox do not take a slot", async function (assert) {
      this.siteSettings.max_oneboxes_per_post = 1;

      const [editor] = await setupRichEditor(
        assert,
        `# http://www.example.com\n\nfoo@example.com\n\n${URL}\n\nb`
      );

      moveCursorTo(editor.view, lastParagraphStart(editor.view.state.doc));
      await settled();

      assert.dom(".onebox-wrapper").exists({ count: 1 });
      assert.dom(".onebox-wrapper").includesText("An interesting article");
    });

    test("keeps marks when demoting an inline onebox", async function (assert) {
      this.siteSettings.max_oneboxes_per_post = 0;

      const [editor] = await setupRichEditor(assert, "see x here");
      const { view } = editor;
      const { schema } = view.state;

      view.dispatch(
        view.state.tr.replaceWith(5, 6, [
          schema.nodes.onebox_inline.create(
            { url: URL, title: "Title" },
            null,
            [schema.marks.strong.create()]
          ),
        ])
      );
      await settled();

      assert.dom("a.inline-onebox").doesNotExist();
      assert.strictEqual(editor.value, `see **${URL}** here`);
    });

    test("show preview past max_oneboxes_per_post keeps the link and shows a toast", async function (assert) {
      this.siteSettings.max_oneboxes_per_post = 0;
      const toasts = this.owner.lookup("service:toasts");

      const [editor] = await setupRichEditor(assert, `a\n\n<${URL}>`, {
        withMenus: true,
      });
      moveCursorTo(editor.view, lastParagraphStart(editor.view.state.doc) + 5);
      await settled();

      await click(".composer-link-toolbar__show-preview");

      assert.dom(".onebox-wrapper").doesNotExist();
      assert.strictEqual(editor.value, `a\n\n<${URL}>`);
      assert.strictEqual(toasts.activeToasts.length, 1);
    });

    test("renders an inline onebox when the cursor moves while it loads", async function (assert) {
      const { promise: gate, resolve: release } = Promise.withResolvers();
      pretender.get("/inline-onebox", async (request) => {
        await gate;
        return [
          200,
          { "Content-Type": "application/json" },
          {
            "inline-oneboxes": request.queryParams.urls.map((url) => ({
              url,
              title: "Loaded title",
            })),
          },
        ];
      });

      const url = "http://www.example.com/loads-slowly.html";
      const [editor] = await setupRichEditor(assert, "see x here\n\nb");
      const { view } = editor;

      const tr = view.state.tr.insertText(url, 5, 6);
      tr.setSelection(TextSelection.atEnd(tr.doc));
      view.dispatch(tr);
      await waitForOneboxScan();

      moveCursorTo(view, 2);
      await waitForOneboxScan();

      release();
      await settled();

      assert.dom("a.inline-onebox").hasText("Loaded title");
    });

    test("saves an inline onebox URL unescaped", async function (assert) {
      const url = "http://www.example.com/~user/has-title.html";
      const [editor] = await setupRichEditor(assert, "see x here");
      const { view } = editor;

      view.dispatch(
        view.state.tr.replaceWith(
          5,
          6,
          view.state.schema.nodes.onebox_inline.create({ url, title: "Title" })
        )
      );
      await settled();

      assert.strictEqual(editor.value, `see ${url} here`);
    });

    test("saves the bracket after a bare link unescaped", async function (assert) {
      pretender.get("/inline-onebox", () => [
        200,
        { "Content-Type": "application/json" },
        { "inline-oneboxes": [] },
      ]);

      const [editor] = await setupRichEditor(assert, `see [${OTHER_URL}] here`);

      assert.strictEqual(editor.value, `see \\[${OTHER_URL}] here`);
    });

    test("ignores nested editor states", async function (assert) {
      const [editor] = await setupRichEditor(assert, `> ${URL}\n>\n> b`);
      const { view } = editor;

      const inner = EditorState.create({
        doc: view.state.doc.firstChild,
        plugins: view.state.plugins,
      });
      const tr = inner.tr.insertText("c", inner.doc.content.size - 1);
      tr.setSelection(TextSelection.atEnd(tr.doc));
      const { state } = inner.applyTransaction(tr);

      assert.strictEqual(oneboxPluginKey.getState(state).find().length, 0);
    });

    // A leading space before a URL alone on its line cooks to an inline
    // onebox, so the rich editor must match and keep the space.
    test("a lone link with a leading space stays an inline onebox", async function (assert) {
      const markdown = ` ${URL}\n\nHey`;
      const [editor] = await setupRichEditor(assert, markdown);
      moveCursorTo(editor.view, lastParagraphStart(editor.view.state.doc));
      await settled();

      assert.dom("a.inline-onebox").exists("renders an inline onebox");
      assert
        .dom(".onebox-wrapper")
        .doesNotExist("does not render a full onebox");
      assert.strictEqual(editor.value, markdown, "keeps the leading space");
    });

    test("editing elsewhere keeps the leading space before a lone link", async function (assert) {
      const [editor] = await setupRichEditor(assert, ` ${URL}\n\nHey`);
      const { view } = editor;

      view.dispatch(
        view.state.tr.insertText("!", view.state.doc.content.size - 1)
      );
      await settled();

      assert.strictEqual(editor.value, ` ${URL}\n\nHey!`);
    });

    test("a lone link with a leading space after a line break stays an inline onebox", async function (assert) {
      const markdown = `Hey\n ${URL}\n\nThere`;
      const [editor] = await setupRichEditor(assert, markdown);
      moveCursorTo(editor.view, lastParagraphStart(editor.view.state.doc));
      await settled();

      assert.dom("a.inline-onebox").exists("renders an inline onebox");
      assert
        .dom(".onebox-wrapper")
        .doesNotExist("does not render a full onebox");
      assert.strictEqual(editor.value, markdown, "keeps the leading space");
    });

    test("holds a lone link inline while the cursor is on its line", async function (assert) {
      const [editor] = await setupRichEditor(assert, "a\n\nb");
      const { view } = editor;

      // Replace the first paragraph's "a" with the URL + a trailing space, and
      // put the cursor right after the space (still on the same line).
      const text = `${URL} `;
      const tr = view.state.tr.insertText(text, 1, 2);
      tr.setSelection(TextSelection.create(tr.doc, 1 + text.length));
      view.dispatch(tr);
      await settled();

      assert.dom("a.inline-onebox").exists("renders an inline onebox");
      assert
        .dom(".onebox-wrapper")
        .doesNotExist("does not render a full onebox yet");
    });

    test("keeps inline formatting off an inline onebox", async function (assert) {
      const [editor] = await setupRichEditor(assert, "a\n\nb");
      const { view } = editor;

      const text = `${URL} `;
      const tr = view.state.tr.insertText(text, 1, 2);
      tr.setSelection(TextSelection.create(tr.doc, 1 + text.length));
      view.dispatch(tr);
      await settled();
      assert.dom("a.inline-onebox").exists();

      view.dispatch(
        view.state.tr.setSelection(TextSelection.create(view.state.doc, 1, 2))
      );
      toggleMark(view.state.schema.marks.code)(view.state, view.dispatch);
      await settled();

      assert.dom("code a.inline-onebox").doesNotExist("the mark is dropped");
      assert.dom("a.inline-onebox").exists("the onebox stays");
    });

    test("keeps the url when an inline onebox is turned into a code block", async function (assert) {
      const [editor] = await setupRichEditor(assert, "a\n\nb");
      const { view } = editor;

      const text = `${URL} `;
      const tr = view.state.tr.insertText(text, 1, 2);
      tr.setSelection(TextSelection.create(tr.doc, 1 + text.length));
      view.dispatch(tr);
      await settled();
      assert.dom("a.inline-onebox").exists();

      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(
            view.state.doc,
            1,
            view.state.doc.firstChild.nodeSize - 1
          )
        )
      );
      codeBlock.commands({ schema: view.state.schema }).formatCode()(
        view.state,
        view.dispatch
      );
      await settled();

      assert.true(editor.value.includes(URL), "the url is kept as text");
    });

    test("leaving a lone inline onebox promotes it to a full card with its own Undo", async function (assert) {
      const [editor] = await setupRichEditor(assert, "a\n\nb");
      const { view } = editor;

      const text = `${URL} `;
      const tr = closeHistory(view.state.tr.insertText(text, 1, 2));
      tr.setSelection(TextSelection.create(tr.doc, 1 + text.length));
      view.dispatch(tr);
      await settled();
      assert.dom("a.inline-onebox").exists("starts as an inline onebox");

      moveCursorTo(view, lastParagraphStart(view.state.doc));
      await settled();

      assert.dom(".onebox-wrapper").exists("promotes to a full onebox");
      assert
        .dom("a.inline-onebox")
        .doesNotExist("is no longer an inline onebox");
      assert.strictEqual(
        editor.value,
        `${URL} \n\nb`,
        "leaves the markdown the user typed alone"
      );

      undo(view.state, view.dispatch);
      assert.dom("a.inline-onebox").exists("undo restores the inline preview");
      undo(view.state, view.dispatch);
      assert.dom("a.inline-onebox").doesNotExist();
      undo(view.state, view.dispatch);
      assert.strictEqual(editor.value, "a\n\nb");
      for (let i = 0; i < 3; i++) {
        redo(view.state, view.dispatch);
      }
      assert.dom(".onebox-wrapper").exists("Redo restores the full card");
    });

    // Top-level URLs never become inline oneboxes, so they reach the full
    // onebox via the scan with their trailing space still present. The full
    // onebox is a block node, so it must replace the whole paragraph rather
    // than split it and leave an empty paragraph behind.
    test("a top-level URL alone on its line becomes a full onebox with no empty paragraph before it", async function (assert) {
      const topLevelUrl = "http://www.example.com";
      pretender.get("/onebox", () => [
        200,
        { "Content-Type": "text/html" },
        '<aside class="onebox"><article class="onebox-body"><h3><a href="http://www.example.com">Example</a></h3></article></aside>',
      ]);

      const [editor] = await setupRichEditor(assert, "x");
      const { view } = editor;

      // Type the URL + trailing space (held as a plain link while editing)...
      view.dispatch(view.state.tr.insertText(`${topLevelUrl} `, 1, 2));
      await settled();
      assert
        .dom(".onebox-wrapper")
        .doesNotExist("stays a plain link while the cursor is on the line");

      // ...then press Enter, which promotes it to a full onebox.
      view.dispatch(view.state.tr.split(view.state.selection.from));
      await settled();

      assert.dom(".onebox-wrapper").exists("becomes a full onebox");
      assert.strictEqual(
        view.state.doc.firstChild.type.name,
        "onebox",
        "the onebox is the first node — no empty paragraph before it"
      );
    });

    test("a full card on a Shift+Enter line keeps the paragraph and hard break", async function (assert) {
      const [editor] = await setupRichEditor(assert, "x");
      const { view } = editor;
      const { schema } = view.state;

      // Build "URL<hard break>asd" with the cursor after the break.
      const linkMark = schema.marks.link.create({
        href: URL,
        markup: "linkify",
      });
      const tr = view.state.tr.replaceWith(1, 2, [
        schema.text(URL, [linkMark]),
        schema.nodes.hard_break.create(),
        schema.text("asd"),
      ]);
      tr.setSelection(TextSelection.create(tr.doc, 1 + URL.length + 1));
      view.dispatch(tr);
      await settled();

      assert.dom(".onebox-wrapper").exists("becomes a full onebox");
      assert.strictEqual(
        view.state.doc.firstChild.child(1).type.name,
        "hard_break"
      );
      assert.strictEqual(
        editor.value,
        `${URL}\nasd`,
        "leaves the markdown the user typed alone"
      );
      assert.false(
        view.state.selection instanceof NodeSelection,
        "the cursor lands after the onebox, not selecting the block"
      );
    });
  }
);
