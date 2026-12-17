import Component from "@glimmer/component";
import {
  findAll,
  render,
  select as selectOption,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { undo } from "prosemirror-history";
import { AllSelection, NodeSelection, TextSelection } from "prosemirror-state";
import { module, test } from "qunit";
import { previewNodeViewFor } from "discourse/components/composer/preview-node-view";
import {
  getExtensions,
  registerRichEditorExtension,
  resetRichEditorExtensions,
} from "discourse/lib/composer/rich-editor-extensions";
import ProsemirrorEditor from "discourse/static/prosemirror/components/prosemirror-editor";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { setupRichEditor } from "discourse/tests/helpers/rich-editor-helper";

let previewRenders = 0;

class PreviewStub extends Component {
  constructor() {
    super(...arguments);
    previewRenders++;
  }

  <template>
    {{! taller than the code face, like a rendered diagram }}
    <span
      class="cb-preview-stub"
      style="display: block; height: 150px"
    >{{@source}}</span>
  </template>
}

const extension = {
  codeBlockPreviews: { mermaid: PreviewStub, chart: PreviewStub },
};

const MARKDOWN = "before\n\n```mermaid height=500\nflowchart\n```\n\nafter";

function findCodeBlock(view) {
  let found;

  view.state.doc.descendants((node, pos) => {
    if (node.type.name === "code_block") {
      found = { node, pos };
      return false;
    }
  });

  return found;
}

function findPreviewBlock(view) {
  let block;
  view.state.doc.descendants((node, pos) => {
    if (node.type.name === "preview_code_block") {
      block = { node, pos };
      return false;
    }
  });
  return block;
}

async function toggleSource(view) {
  const { pos } = findPreviewBlock(view);

  previewNodeViewFor(view.nodeDOM(pos)).toggleSource();
  await settled();
}

// PM resolves clicks through posAtCoords, so the synthetic events must carry
// the element's real coordinates
async function clickAt(element) {
  const rect = element.getBoundingClientRect();
  const coords = {
    button: 0,
    clientX: rect.left + rect.width / 2,
    clientY: rect.top + rect.height / 2,
  };

  await triggerEvent(element, "mousedown", coords);
  await triggerEvent(element, "mouseup", coords);
  await triggerEvent(element, "click", coords);
}

module(
  "Integration | Component | prosemirror-editor - code block preview",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(async function () {
      previewRenders = 0;
      await resetRichEditorExtensions();
      registerRichEditorExtension(extension);
    });

    hooks.afterEach(async function () {
      // the registration is global: leaking it would add the language to
      // other modules' selectors
      await resetRichEditorExtensions();
    });

    test("renders the registered preview in place of the code", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);

      assert
        .dom(".composer-code-block-preview-node .cb-preview-stub")
        .hasText("flowchart");
      assert
        .dom(".composer-code-block-preview-node")
        .hasClass("composer-preview-node", "reuses the preview block frame");
      assert
        .dom(".composer-code-block-preview-node:not(.--source)")
        .exists("the code face is hidden while previewing");

      const { node } = findPreviewBlock(editorClass.view);
      assert.true(node.isAtom, "the editor treats the preview as one block");
      assert.true(
        node.type.spec.isolating,
        "neighboring text cannot join its source"
      );

      assert.strictEqual(
        editorClass.value,
        MARKDOWN,
        "the info string round-trips byte-identically"
      );
    });

    test("AI-generated code keeps its badge on both faces", async function (assert) {
      const markdown = "```mermaid ai\nflowchart\n```";
      const [editorClass] = await setupRichEditor(assert, markdown);
      const { view } = editorClass;

      assert
        .dom(
          ".composer-code-block-preview-node[data-code-ai='true'] > .ai-badge"
        )
        .exists("the rendered preview shows the AI badge");

      await toggleSource(view);

      assert
        .dom("pre[data-code-ai='true'] > .ai-badge")
        .exists("the source shows the same AI badge");
      assert.strictEqual(
        editorClass.value,
        markdown,
        "the fence marker is preserved"
      );
    });

    test("uses previews from the editor's explicit extensions", async function (assert) {
      const extensions = [
        ...getExtensions().filter((item) => item !== extension),
        { codeBlockPreviews: { local: PreviewStub } },
      ];

      const markdown = "```local\nexample\n```";

      await render(
        <template>
          <ProsemirrorEditor @extensions={{extensions}} @value={{markdown}} />
        </template>
      );

      assert
        .dom(".cb-preview-stub")
        .hasText("example", "the editor-local preview renders");
    });

    test("excludes previews whose markdown features the editor does not cook", async function (assert) {
      registerRichEditorExtension({
        markdownFeatures: ["topic-only-preview"],
        codeBlockPreviews: { restricted: PreviewStub },
      });
      const markdownOptions = { featuresOverride: [] };
      const markdown = "```restricted\nexample\n```";

      await render(
        <template>
          <ProsemirrorEditor
            @markdownOptions={{markdownOptions}}
            @value={{markdown}}
          />
        </template>
      );

      assert
        .dom(".cb-preview-stub")
        .doesNotExist("the excluded preview does not render");
      assert.dom("pre code").hasText("example", "the fence stays editable");
      assert.false(
        findAll("pre .code-language-select option:not(:first-child)").some(
          (option) => option.value === "restricted"
        ),
        "the excluded preview is not offered by the picker"
      );
    });

    test("leaves unregistered languages untouched", async function (assert) {
      const [editorClass] = await setupRichEditor(
        assert,
        "```ruby\nputs 1\n```"
      );

      assert.dom(".composer-code-block-preview-node").doesNotExist();
      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist();
      assert.dom("pre code").hasText("puts 1");
      assert.dom("pre .code-language-select").exists();
      assert.strictEqual(editorClass.value, "```ruby\nputs 1\n```");
    });

    test("flips to the code face and back without re-rendering per keystroke", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;

      const initialRenders = previewRenders;

      await toggleSource(view);

      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist("the preview is put away");
      assert
        .dom(".composer-code-block-preview-node.--source pre code")
        .hasText("flowchart");

      const { node, pos } = findCodeBlock(view);
      assert.true(
        view.state.selection instanceof TextSelection,
        "the caret is a text selection"
      );
      assert.strictEqual(
        view.state.selection.$head.parent,
        node,
        "inside the code"
      );
      assert.strictEqual(
        view.state.selection.$head.parentOffset,
        node.content.size,
        "at its end"
      );

      // type into the code face
      view.dispatch(
        view.state.tr.insertText(" xy", pos + 1 + node.content.size)
      );
      await settled();

      assert.strictEqual(
        previewRenders,
        initialRenders,
        "typing does not render the preview"
      );

      await toggleSource(view);

      assert.dom(".cb-preview-stub").hasText("flowchart xy");
      assert.strictEqual(
        previewRenders,
        initialRenders,
        "showing the preview again reuses the component"
      );
      assert.true(
        view.state.selection instanceof NodeSelection,
        "the block is selected, so its toolbar stays up"
      );
      assert.strictEqual(
        editorClass.value,
        "before\n\n```mermaid height=500\nflowchart xy\n```\n\nafter"
      );
    });

    test("moving a caret into source reveals it", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      const { pos } = findCodeBlock(view);

      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos + 3)
        )
      );
      await settled();

      assert
        .dom(".composer-code-block-preview-node.--source pre code")
        .hasText("flowchart", "the restored caret stays visible");
    });

    test("undo reveals the source when it restores a text range", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      await toggleSource(view);
      const { pos } = findCodeBlock(view);
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos + 1, pos + 5)
        )
      );
      view.dispatch(view.state.tr.insertText("diagram"));
      await settled();
      await toggleSource(view);

      undo(view.state, view.dispatch);
      await settled();

      assert.strictEqual(
        view.state.doc.textBetween(
          view.state.selection.from,
          view.state.selection.to
        ),
        "flow",
        "undo restores the selected text"
      );
      assert
        .dom(".composer-code-block-preview-node.--source code")
        .hasText("flowchart", "the restored selection is visible");
    });

    test("backspace after the block selects it instead of merging", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      const { node, pos } = findPreviewBlock(view);

      // start of the "after" paragraph
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos + node.nodeSize + 1)
        )
      );
      await settled();

      await triggerKeyEvent(".ProseMirror", "keydown", "Backspace");

      assert.true(view.state.selection instanceof NodeSelection);
      assert.strictEqual(view.state.selection.from, pos);
      assert.strictEqual(editorClass.value, MARKDOWN, "nothing merged");
    });

    test("delete before the block selects it instead of merging", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      const { pos } = findPreviewBlock(view);

      // end of the "before" paragraph
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos - 1)
        )
      );
      await settled();

      await triggerKeyEvent(".ProseMirror", "keydown", "Delete");

      assert.true(view.state.selection instanceof NodeSelection);
      assert.strictEqual(view.state.selection.from, pos);
      assert.strictEqual(editorClass.value, MARKDOWN, "nothing merged");
    });

    test("backspace from a nested neighbor selects the block instead of merging", async function (assert) {
      const markdown = "```mermaid\nflowchart\n```\n\n* item";
      const [editorClass] = await setupRichEditor(assert, markdown);
      const { view } = editorClass;
      const { node, pos } = findPreviewBlock(view);

      // start of the list item's paragraph: the boundary at the caret's own
      // depth has no node before it, so the guard has to look further out
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos + node.nodeSize + 3)
        )
      );
      await settled();

      await triggerKeyEvent(".ProseMirror", "keydown", "Backspace");

      assert.true(view.state.selection instanceof NodeSelection);
      assert.strictEqual(view.state.selection.from, pos);
      assert.strictEqual(editorClass.value, markdown, "nothing merged");
    });

    test("delete from a nested neighbor selects the block instead of merging", async function (assert) {
      const markdown = "> quote\n\n```mermaid\nflowchart\n```";
      const [editorClass] = await setupRichEditor(assert, markdown);
      const { view } = editorClass;
      const { pos } = findPreviewBlock(view);

      // end of the blockquote's paragraph
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos - 2)
        )
      );
      await settled();

      await triggerKeyEvent(".ProseMirror", "keydown", "Delete");

      assert.true(view.state.selection instanceof NodeSelection);
      assert.strictEqual(view.state.selection.from, pos);
      assert.strictEqual(editorClass.value, markdown, "nothing merged");
    });

    test("backspace into a nested previewing block selects it instead of merging", async function (assert) {
      const markdown = "> ```mermaid\n> flowchart\n> ```\n\nafter";
      const [editorClass] = await setupRichEditor(assert, markdown);
      const { view } = editorClass;
      const { pos } = findPreviewBlock(view);

      // the block is nested, so the boundary's own neighbour is the
      // blockquote, not the textblock a join would descend into
      let afterPos;
      view.state.doc.descendants((node, at) => {
        if (node.type.name === "paragraph" && node.textContent === "after") {
          afterPos = at + 1;
        }
      });

      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, afterPos)
        )
      );
      await settled();

      await triggerKeyEvent(".ProseMirror", "keydown", "Backspace");

      assert.true(view.state.selection instanceof NodeSelection);
      assert.strictEqual(view.state.selection.from, pos);
      assert.strictEqual(editorClass.value, markdown, "nothing merged");
    });

    test("select-all removes the block, and undo brings the preview back", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;

      view.dispatch(
        view.state.tr.setSelection(new AllSelection(view.state.doc))
      );
      view.dispatch(view.state.tr.deleteSelection());
      await settled();

      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist();
      assert.strictEqual(findCodeBlock(view), undefined);

      undo(view.state, view.dispatch);
      await settled();

      assert.dom(".cb-preview-stub").hasText("flowchart");
      assert.strictEqual(editorClass.value, MARKDOWN);
    });

    test("undoing a block deleted while showing source restores it on the preview face", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;

      await toggleSource(view);
      assert.dom(".composer-code-block-preview-node.--source pre").exists();

      view.dispatch(
        view.state.tr.setSelection(new AllSelection(view.state.doc))
      );
      view.dispatch(view.state.tr.deleteSelection());
      await settled();

      undo(view.state, view.dispatch);
      await settled();

      assert.dom(".cb-preview-stub").hasText("flowchart");
      assert
        .dom(".composer-code-block-preview-node.--source pre")
        .doesNotExist();
      assert.strictEqual(editorClass.value, MARKDOWN);
    });

    test("switching the language away drops the preview, and back picks it up", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      let { pos } = findCodeBlock(view);

      view.dispatch(
        view.state.tr.setNodeMarkup(pos, null, { params: "javascript" })
      );
      await settled();

      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist();
      assert.dom("pre code").hasText("flowchart", "a plain code block again");
      assert.strictEqual(
        editorClass.value,
        "before\n\n```javascript\nflowchart\n```\n\nafter"
      );

      ({ pos } = findCodeBlock(view));
      view.dispatch(
        view.state.tr.setNodeMarkup(pos, null, { params: "mermaid" })
      );
      await settled();

      assert.dom(".cb-preview-stub").hasText("flowchart");
      assert.strictEqual(
        editorClass.value,
        "before\n\n```mermaid\nflowchart\n```\n\nafter"
      );
    });

    test("the selector preserves fence options when changing languages", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;

      await toggleSource(view);

      const select = document.querySelector(".code-language-select");
      select.value = "chart";
      await triggerEvent(select, "change");

      assert.strictEqual(
        editorClass.value,
        "before\n\n```chart height=500\nflowchart\n```\n\nafter",
        "options survive changing to another previewable language"
      );

      select.value = "ruby";
      await triggerEvent(select, "change");

      assert.strictEqual(
        editorClass.value,
        "before\n\n```ruby height=500\nflowchart\n```\n\nafter",
        "options survive changing to a plain language"
      );
    });

    test("picking a previewed language in the selector keeps the code face", async function (assert) {
      const [editorClass] = await setupRichEditor(
        assert,
        "```ruby\nflowchart\n```"
      );
      const { view } = editorClass;

      const select = document.querySelector(".code-language-select");
      select.value = "mermaid";
      await triggerEvent(select, "change");

      assert
        .dom(".composer-code-block-preview-node.--source pre code")
        .hasText("flowchart", "still on the code face");
      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist();
      assert.strictEqual(editorClass.value, "```mermaid\nflowchart\n```");

      await toggleSource(view);

      assert.dom(".cb-preview-stub").hasText("flowchart");
    });

    test("the selector supports registered preview languages with punctuation", async function (assert) {
      registerRichEditorExtension({ codeBlockPreviews: { "C#": PreviewStub } });
      const [editorClass] = await setupRichEditor(
        assert,
        "```ruby height=500\nexample\n```"
      );

      await selectOption(".code-language-select", "c#");

      assert
        .dom(
          '.composer-code-block-preview-node.--source[data-language="c#"] .code-language-select'
        )
        .hasValue("c#", "the picker keeps the newly selected source face");

      await toggleSource(editorClass.view);

      assert
        .dom('[data-language="c#"] .cb-preview-stub')
        .hasText("example", "the registered preview renders");
      assert.strictEqual(
        editorClass.value,
        "```c# height=500\nexample\n```",
        "the language and fence options round-trip"
      );
    });

    test("clicking the preview face selects the block, clicking the code face places the caret", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      const { node, pos } = findCodeBlock(view);
      const { pos: previewPos } = findPreviewBlock(view);

      await clickAt(document.querySelector(".composer-preview-node__preview"));

      assert.true(
        view.state.selection instanceof NodeSelection,
        "the block is node-selected, so its toolbar can show"
      );
      assert.strictEqual(view.state.selection.from, previewPos);

      await toggleSource(view);
      await clickAt(
        document.querySelector(
          ".composer-code-block-preview-node.--source pre code"
        )
      );

      assert.true(
        view.state.selection instanceof TextSelection,
        "the code face takes a caret"
      );
      assert.strictEqual(
        view.state.selection.$head.parent,
        view.state.doc.nodeAt(pos),
        "inside the block"
      );
      assert.strictEqual(node.attrs.params, "mermaid height=500");
    });

    test("switching faces keeps the preview footprint", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      const { pos } = findPreviewBlock(view);
      const block = view.nodeDOM(pos);
      const previewHeight = block.offsetHeight;

      assert.true(previewHeight >= 150, "the preview face is tall");
      await toggleSource(view);

      assert.strictEqual(
        block.offsetHeight,
        previewHeight,
        "the faces share the same footprint"
      );
      assert
        .dom(".composer-preview-node__source code")
        .hasText("flowchart", "the editor is in the source face");
    });

    test("the selector shows the language, not the info-string tail", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;

      await toggleSource(view);

      const select = document.querySelector(".code-language-select");

      assert.strictEqual(select.value, "mermaid", "the language is selected");
      assert.strictEqual(
        select.options[0].textContent,
        "",
        "a known language needs no placeholder option"
      );
    });

    test("the code face exposes its language to CSS too", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);

      await toggleSource(editorClass.view);

      assert
        .dom(".composer-code-block-preview-node.--source")
        .hasAttribute("data-language", "mermaid");
    });

    test("a previewing block exposes its language to CSS", async function (assert) {
      await setupRichEditor(assert, MARKDOWN);

      assert
        .dom(".composer-code-block-preview-node")
        .hasAttribute("data-language", "mermaid");
    });

    test("a language matches its preview regardless of case", async function (assert) {
      await setupRichEditor(assert, "```MerMaid\nflowchart\n```");

      assert.dom(".cb-preview-stub").hasText("flowchart");
    });

    test("foreign DOM mounted into the code face is left alone", async function (assert) {
      // the preview toolbar portals into the block's dom; reading that
      // mutation back into the document looped redraw against re-portal
      // until the editor hung
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;

      await toggleSource(view);

      const pre = document.querySelector(
        ".composer-code-block-preview-node.--source pre"
      );
      const portal = document.createElement("div");
      portal.className = "fake-toolbar";
      portal.textContent = "portaled toolbar";
      pre.appendChild(portal);

      // the DOM observer flushes on its own timeout, which settled() does not
      // wait for, so a redraw has to be given a real chance to happen
      await new Promise((resolve) => setTimeout(resolve, 50));
      await settled();

      assert
        .dom(".composer-code-block-preview-node.--source pre .fake-toolbar")
        .exists("the mounted element is not torn down by a redraw");
      assert.strictEqual(
        editorClass.value,
        MARKDOWN,
        "and nothing leaks into the document"
      );

      portal.remove();
      await settled();
    });

    test("switching an empty block to a previewed language keeps a working code face", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, "```ruby\nx\n```");
      const { view } = editorClass;
      const { node, pos } = findCodeBlock(view);

      // empty the block with the caret inside, like a user clearing it
      const emptying = view.state.tr.delete(
        pos + 1,
        pos + 1 + node.content.size
      );
      emptying.setSelection(TextSelection.create(emptying.doc, pos + 1));
      view.dispatch(emptying);
      await settled();

      const select = document.querySelector(".code-language-select");
      select.value = "mermaid";
      await triggerEvent(select, "change");

      assert.dom("pre code").exists("still on the code face");
      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist();

      view.dispatch(
        view.state.tr.insertText("flowchart", findCodeBlock(view).pos + 1)
      );
      await settled();

      assert
        .dom("pre code")
        .hasText("flowchart", "typing lands in the block and does not flip it");
      assert.strictEqual(editorClass.value, "```mermaid\nflowchart\n```");

      await toggleSource(view);
      assert.dom(".cb-preview-stub").hasText("flowchart");
    });

    test("arrow keys select a previewing block instead of stalling at it", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      const { pos } = findPreviewBlock(view);
      view.focus();

      const isBlockSelected = () =>
        view.state.selection instanceof NodeSelection &&
        view.state.selection.from === pos;

      // ArrowDown from anywhere on the last line of the paragraph above
      view.dispatch(
        view.state.tr.setSelection(TextSelection.create(view.state.doc, 2))
      );
      await triggerKeyEvent(".ProseMirror", "keydown", "ArrowDown");
      assert.true(isBlockSelected(), "ArrowDown selects the block");

      // ArrowUp from the paragraph below
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(
            view.state.doc,
            pos + view.state.doc.nodeAt(pos).nodeSize + 2
          )
        )
      );
      await triggerKeyEvent(".ProseMirror", "keydown", "ArrowUp");
      assert.true(isBlockSelected(), "ArrowUp selects the block");

      // ArrowRight from the end of the paragraph above
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos - 1)
        )
      );
      await triggerKeyEvent(".ProseMirror", "keydown", "ArrowRight");
      assert.true(isBlockSelected(), "ArrowRight selects the block");

      // ArrowLeft from the start of the paragraph below
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(
            view.state.doc,
            pos + view.state.doc.nodeAt(pos).nodeSize + 1
          )
        )
      );
      await triggerKeyEvent(".ProseMirror", "keydown", "ArrowLeft");
      assert.true(isBlockSelected(), "ArrowLeft selects the block");
    });

    test("undoing conversion to a paragraph restores the visible code caret", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, MARKDOWN);
      const { view } = editorClass;
      await toggleSource(view);
      const { pos } = findCodeBlock(view);
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos + 1)
        )
      );

      await triggerKeyEvent(view.dom, "keydown", "Backspace");
      assert.strictEqual(
        editorClass.value,
        "before\n\nflowchart\n\nafter",
        "Backspace converts the source to a paragraph"
      );

      undo(view.state, view.dispatch);
      await settled();
      assert.strictEqual(
        editorClass.value,
        MARKDOWN,
        "undo restores the original fence"
      );
      assert
        .dom(".composer-code-block-preview-node.--source code")
        .hasText("flowchart", "undo also reveals the restored caret");
    });

    test("focusing at the end leaves the final preview safe from Backspace", async function (assert) {
      let manipulation;
      const markdown = "```mermaid\nflowchart\n```";
      let value = markdown;
      const onSetup = (editor) => {
        manipulation = editor;
      };
      const onChange = (event) => {
        value = event.target.value;
      };

      await render(
        <template>
          <ProsemirrorEditor
            @change={{onChange}}
            @onSetup={{onSetup}}
            @trailingParagraph={{false}}
            @value={{markdown}}
          />
        </template>
      );

      const { view } = manipulation;
      assert.strictEqual(
        view.state.doc.lastChild.type.name,
        "preview_code_block",
        "the preview is the last block"
      );

      manipulation.putCursorAtEnd();
      await settled();

      assert.true(view.state.selection.empty, "focus leaves a caret");
      assert.strictEqual(
        view.state.selection.head,
        view.state.doc.content.size,
        "the caret is after the preview"
      );

      await triggerKeyEvent(view.dom, "keydown", "Backspace");

      assert
        .dom(".cb-preview-stub")
        .hasText("flowchart", "one Backspace keeps the preview");
      assert.strictEqual(value, markdown, "the fence source survives");
    });

    test("Code converts a selected preview to paragraphs like its source face", async function (assert) {
      let manipulation;
      const [editor] = await setupRichEditor(assert, MARKDOWN, {
        onSetup: (value) => (manipulation = value),
      });
      const { view } = editor;
      const { pos } = findPreviewBlock(view);
      view.dispatch(
        view.state.tr.setSelection(NodeSelection.create(view.state.doc, pos))
      );

      manipulation.formatCode();
      await settled();

      assert
        .dom(".ProseMirror > p:nth-child(2)")
        .hasText("flowchart", "the source becomes ordinary text");
      assert.strictEqual(
        editor.value,
        "before\n\nflowchart\n\nafter",
        "Code removes the fence"
      );

      manipulation.formatCode();
      await settled();

      assert
        .dom("pre code")
        .hasText("flowchart", "Code restores a fence around the selected text");
    });

    test("an inherited property name stays a plain code block language", async function (assert) {
      await setupRichEditor(assert, "```constructor\nexample\n```");

      assert.dom("pre code").hasText("example", "the fence renders as source");
      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist("no preview is registered");
    });

    test("horizontal arrows respect the visual edge of RTL text", async function (assert) {
      const [editorClass] = await setupRichEditor(
        assert,
        "שלום\n\n```mermaid\nflowchart\n```"
      );
      const { view } = editorClass;
      const { pos } = findPreviewBlock(view);
      view.dom.dir = "rtl";
      view.focus();
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, pos - 1)
        )
      );

      await triggerKeyEvent(view.dom, "keydown", "ArrowRight");
      assert.true(
        view.state.selection instanceof TextSelection,
        "moving into the paragraph keeps the text selection"
      );

      await triggerKeyEvent(view.dom, "keydown", "ArrowLeft");
      assert.true(
        view.state.selection instanceof NodeSelection,
        "moving out of the paragraph selects a block"
      );
      assert.strictEqual(
        view.state.selection.from,
        pos,
        "the preview is selected"
      );
    });

    test("arrow keys are untouched next to a plain code block", async function (assert) {
      const [editorClass] = await setupRichEditor(
        assert,
        "before\n\n```ruby\nx\n```"
      );
      const { view } = editorClass;

      view.dispatch(
        view.state.tr.setSelection(TextSelection.create(view.state.doc, 2))
      );
      await triggerKeyEvent(".ProseMirror", "keydown", "ArrowDown");

      assert.false(
        view.state.selection instanceof NodeSelection,
        "no node selection is forced"
      );
    });

    test("an empty block starts on its code face and stays while typing", async function (assert) {
      const [editorClass] = await setupRichEditor(assert, "");
      const { view } = editorClass;
      const { schema } = view.state;

      const block = schema.nodes.code_block.create({ params: "mermaid" });
      view.dispatch(
        view.state.tr.replaceWith(0, view.state.doc.content.size, block)
      );
      await settled();

      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist();
      assert.dom("pre code").exists("the code face is shown");

      const { pos } = findCodeBlock(view);
      view.dispatch(view.state.tr.insertText("flowchart", pos + 1));
      await settled();

      assert
        .dom("pre code")
        .hasText("flowchart", "typing does not flip the block");
      assert
        .dom(
          ".composer-code-block-preview-node:not(.--source) .cb-preview-stub"
        )
        .doesNotExist();

      await toggleSource(view);

      assert.dom(".cb-preview-stub").hasText("flowchart");
    });
  }
);
