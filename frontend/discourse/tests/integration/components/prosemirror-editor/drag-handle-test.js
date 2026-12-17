import Service from "@ember/service";
import {
  clearRender,
  click,
  find,
  findAll,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { redo, undo } from "prosemirror-history";
import { NodeSelection, TextSelection } from "prosemirror-state";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  nodeActionsFor,
  resetRichEditorExtensions,
} from "discourse/lib/composer/rich-editor-extensions";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { setupRichEditor } from "discourse/tests/helpers/rich-editor-helper";
import { stubPointerCapture } from "discourse/tests/helpers/ui-kit/pointer-gesture-helper";

const DOC = "First paragraph.\n\nSecond paragraph.\n\nThird paragraph.";
const NESTED_DOC =
  "* Parent\n  * First nested\n  * Second nested\n\nLast paragraph.";
const NESTED_LEVEL_DOC = "* Parent\n  * Nested\n* Sibling";

function handle() {
  return find(".composer-drag-handle");
}

/** The viewport position of the containing block the handle's offsets use. */
function hostOrigin() {
  const host = handle().offsetParent;
  const bounds = host.getBoundingClientRect();

  return {
    top: bounds.top + host.clientTop,
    left: bounds.left + host.clientLeft,
  };
}

/** Viewport coordinates as the handle writes them into its inline style. */
function local({ top = 0, left = 0 }) {
  const origin = hostOrigin();

  return { top: top - origin.top, left: left - origin.left };
}

/** Where the handle's inline `left` lands for a block starting at `element`. */
function besideLeft(view, element) {
  const gutter =
    view.dom.getBoundingClientRect().left -
    parseFloat(getComputedStyle(document.documentElement).fontSize) / 2;

  return local({
    left: Math.max(
      gutter,
      element.getBoundingClientRect().left - handle().offsetWidth - 4
    ),
  }).left;
}

async function hoverElement(view, element, { nudge = 0 } = {}) {
  const rect = element.getBoundingClientRect();

  view.dom.dispatchEvent(
    new PointerEvent("pointermove", {
      bubbles: true,
      clientX: rect.left + 20 + nudge,
      clientY: rect.top + 6,
    })
  );
  await settled();

  return element;
}

/** Puts the pointer over a block, which is what reveals its handle. */
async function hoverBlock(view, index) {
  const block = view.dom.children[index];

  return hoverElement(view, block);
}

/** Hovers `source`, then drags its handle onto the top or bottom half of `target`. */
async function dragOnto(view, source, target, { after = false } = {}) {
  await hoverElement(view, source);
  stubPointerCapture(handle());
  const bounds = target.getBoundingClientRect();
  const to = {
    pointerId: 1,
    clientX: bounds.left + 5,
    clientY: after ? bounds.bottom - 1 : bounds.top + 1,
  };
  await triggerEvent(handle(), "pointerdown", {
    button: 0,
    pointerId: 1,
    clientX: 20,
    clientY: 80,
  });
  await triggerEvent(handle(), "pointermove", to);
  await triggerEvent(handle(), "pointerup", to);
}

/** The first top-level block, as the handle would resolve it. */
function firstBlock(view) {
  const pos = 0;
  return { node: view.state.doc.nodeAt(pos), pos, view, pluginParams: {} };
}

function classNames(items) {
  return items.map((item) => (item.divider ? "---" : item.className));
}

module(
  "Integration | Component | prosemirror-editor - drag handle",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.afterEach(() => resetRichEditorExtensions());

    test("a handle appears for the block under the pointer", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      assert
        .dom(".composer-drag-handle")
        .exists("one handle serves every block");
      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--visible", "and stays out of the way until wanted");

      await hoverBlock(view, 0);
      assert
        .dom(".composer-drag-handle")
        .hasClass("--visible")
        .hasAttribute(
          "tabindex",
          "-1",
          "a pointer-revealed handle does not interrupt keyboard focus order"
        );
      assert.strictEqual(
        parseFloat(handle().style.left),
        local({
          left:
            view.dom.getBoundingClientRect().left -
            parseFloat(getComputedStyle(document.documentElement).fontSize) / 2,
        }).left,
        "the handle floats half a rem across the editor edge"
      );

      // The placement is read off the inline style rather than the rendered
      // rect: a rendering test loads no stylesheet, so the handle is never
      // actually positioned.
      const first = handle().style.top;
      await hoverBlock(view, 2);

      assert.notStrictEqual(
        handle().style.top,
        first,
        "and follows the pointer from block to block"
      );
    });

    test("a handle stays inside the visible editor viewport", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      const block = view.dom.children[0];
      const scrollport = view.dom.parentElement;
      const blockBounds = sinon.stub(block, "getBoundingClientRect");
      sinon.stub(handle(), "offsetHeight").get(() => 24);
      sinon.stub(view, "posAtCoords").returns({ pos: 1 });
      sinon.stub(scrollport, "clientHeight").get(() => 100);
      sinon.stub(scrollport, "clientTop").get(() => 0);
      sinon.stub(scrollport, "getBoundingClientRect").returns({
        top: 0,
        right: 200,
        bottom: 100,
        left: 0,
        width: 200,
        height: 100,
      });

      blockBounds.returns({
        top: -1,
        right: 200,
        bottom: 23,
        left: 0,
        width: 200,
        height: 24,
      });
      await hoverElement(view, block);

      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--visible", "a handle above the viewport is hidden")
        .hasAttribute("tabindex", "-1", "it cannot receive keyboard focus")
        .hasAria(
          "hidden",
          "true",
          "it is also hidden from assistive technology"
        );

      blockBounds.returns({
        top: 80,
        right: 200,
        bottom: 104,
        left: 0,
        width: 200,
        height: 24,
      });
      await hoverElement(view, block);

      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--visible", "a handle below the viewport is hidden")
        .hasAttribute("tabindex", "-1", "it remains outside the tab order")
        .hasAria(
          "hidden",
          "true",
          "it remains hidden from assistive technology"
        );
    });

    test("a long block keeps its handle reachable after its first line scrolls away", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      const block = view.dom.firstElementChild;
      const scrollport = view.dom.parentElement;
      sinon.stub(handle(), "offsetHeight").get(() => 24);
      sinon.stub(view, "posAtCoords").returns({ pos: 1 });
      sinon.stub(scrollport, "clientHeight").get(() => 100);
      sinon.stub(scrollport, "clientTop").get(() => 0);
      sinon
        .stub(scrollport, "getBoundingClientRect")
        .returns(new DOMRect(0, 10, 200, 100));
      sinon
        .stub(block, "getBoundingClientRect")
        .returns(new DOMRect(0, -200, 200, 400));
      await triggerEvent(view.dom, "pointermove", { clientX: 15, clientY: 50 });
      assert.dom(handle()).hasClass("--visible", "the grip remains available");
      assert.strictEqual(
        parseFloat(handle().style.top),
        local({ top: 10 }).top,
        "it lines up with the visible top edge"
      );
    });

    test("nested list items have their own drag target", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;
      const nestedItems = findAll(".ProseMirror > ul > li > ul > li");
      sinon.stub(handle(), "offsetWidth").get(() => 20);

      assert.strictEqual(
        nestedItems.length,
        2,
        "the fixture contains two nested siblings"
      );

      await hoverElement(view, nestedItems[1]);

      assert.strictEqual(
        parseFloat(handle().style.left),
        besideLeft(view, nestedItems[1].parentElement),
        "the handle sits just before the nested list, not at the editor's edge"
      );

      stubPointerCapture(handle());
      const firstBounds = nestedItems[0].getBoundingClientRect();
      const from = {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 80,
      };
      const to = {
        pointerId: 1,
        clientX: firstBounds.left + 5,
        clientY: firstBounds.top + 1,
      };
      await triggerEvent(handle(), "pointerdown", from);
      await triggerEvent(handle(), "pointermove", to);

      assert.strictEqual(
        view.state.selection.node.textContent,
        "Second nested",
        "the nested list item itself is selected"
      );
      assert.strictEqual(
        parseFloat(find(".composer-drag-handle__drop-indicator").style.left),
        local({ left: firstBounds.left }).left,
        "the insertion marker stays at the nested level"
      );

      await triggerEvent(handle(), "pointerup", to);

      assert.true(
        editor.value.indexOf("* Second nested") <
          editor.value.indexOf("* First nested"),
        "the nested siblings are reordered without flattening the list"
      );
    });

    test("a whole list lines up with its first item", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;
      const list = view.dom.children[0];
      const firstItem = list.querySelector(":scope > li");
      const posAtCoords = sinon.stub(view, "posAtCoords").returns({ pos: 1 });

      await hoverElement(view, list);

      assert.strictEqual(
        view.state.doc.nodeAt(0).type.name,
        "bullet_list",
        "the fixture's first block is the list"
      );
      const listTop = handle().style.top;
      const listLeft = handle().style.left;

      posAtCoords.restore();
      await hoverElement(view, firstItem, { nudge: 3 });

      assert.strictEqual(
        handle().style.top,
        listTop,
        "the whole-list handle sits on its first item's line"
      );
      assert.strictEqual(
        handle().style.left,
        listLeft,
        "in the same column as the item's own handle"
      );
    });

    test("the handle steps in as far as the block it holds", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;
      const parent = view.dom.querySelector("li");
      const nested = parent.querySelector("li");

      await hoverElement(view, parent, { nudge: 3 });
      const parentLeft = parseFloat(handle().style.left);

      await hoverElement(view, nested, { nudge: 3 });
      const nestedLeft = parseFloat(handle().style.left);

      assert.strictEqual(
        parentLeft,
        besideLeft(view, parent.parentElement),
        "a top-level item's handle sits before its list"
      );
      assert.strictEqual(
        nestedLeft,
        besideLeft(view, nested.parentElement),
        "a nested item's before the nested list"
      );
      assert.true(
        nestedLeft > parentLeft,
        "which puts it further in than its parent's"
      );
    });

    test("crossing a list marker keeps the first item targeted", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;
      const firstItem = find(".ProseMirror > ul > li");
      let firstItemPos;

      view.state.doc.descendants((node, pos) => {
        if (firstItemPos === undefined && node.type.name === "list_item") {
          firstItemPos = pos;
        }
      });

      sinon.stub(handle(), "offsetWidth").get(() => 20);
      sinon.stub(handle(), "offsetHeight").get(() => 24);
      sinon
        .stub(view, "posAtCoords")
        .onFirstCall()
        .returns({ pos: firstItemPos + 2 })
        .onSecondCall()
        .returns({ pos: 1 });

      await hoverElement(view, firstItem);

      const itemBounds = firstItem.getBoundingClientRect();
      const origin = hostOrigin();
      const handleLeft = parseFloat(handle().style.left) + origin.left;
      const handleTop = parseFloat(handle().style.top) + origin.top;
      view.dom.dispatchEvent(
        new PointerEvent("pointermove", {
          bubbles: true,
          clientX: (handleLeft + handle().offsetWidth + itemBounds.left) / 2,
          clientY: itemBounds.top + 6,
        })
      );
      await settled();

      stubPointerCapture(handle());
      await triggerEvent(handle(), "pointerdown", {
        button: 0,
        pointerId: 1,
        clientX: handleLeft + 10,
        clientY: handleTop + 6,
      });
      await triggerEvent(handle(), "pointermove", {
        pointerId: 1,
        clientX: handleLeft + 16,
        clientY: handleTop + 12,
      });

      assert.strictEqual(
        view.state.selection.node.type.name,
        "list_item",
        "reaching for the grip does not replace the item with its parent list"
      );

      assert
        .dom(".composer-drag-handle__preview")
        .hasText(
          "Parent First nested Second nested",
          "the preview identifies the dragged content"
        );
      await triggerEvent(handle(), "pointercancel", {
        pointerId: 1,
        clientX: handleLeft + 16,
        clientY: handleTop + 12,
      });
    });

    test("a nested item can be moved to a compatible list level", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_LEVEL_DOC);
      const { view } = editor;
      const nested = find(".ProseMirror > ul > li > ul > li");
      const sibling = findAll(".ProseMirror > ul > li")[1];

      await hoverElement(view, nested);
      stubPointerCapture(handle());

      const targetBounds = sibling.getBoundingClientRect();
      const from = {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 80,
      };
      const to = {
        pointerId: 1,
        clientX: targetBounds.left + 5,
        clientY: targetBounds.top + 1,
      };
      await triggerEvent(handle(), "pointerdown", from);
      await triggerEvent(handle(), "pointermove", to);
      await triggerEvent(handle(), "pointerup", to);

      assert
        .dom(".ProseMirror > ul > li")
        .exists({ count: 3 }, "the item is inserted at the outer list level");
      assert
        .dom(".ProseMirror li > ul > li")
        .doesNotExist("the emptied nested list is removed");
      assert.strictEqual(
        editor.value,
        "* Parent\n* Nested\n* Sibling",
        "the item keeps its list-item content while changing levels"
      );
    });

    test("a list item can be moved into a compatible nested list", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_LEVEL_DOC);
      const { view } = editor;
      const nested = find(".ProseMirror > ul > li > ul > li");
      const sibling = findAll(".ProseMirror > ul > li")[1];

      await hoverElement(view, sibling);
      stubPointerCapture(handle());

      const targetBounds = nested.getBoundingClientRect();
      const from = {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 80,
      };
      const to = {
        pointerId: 1,
        clientX: targetBounds.left + 5,
        clientY: targetBounds.bottom - 1,
      };
      await triggerEvent(handle(), "pointerdown", from);
      await triggerEvent(handle(), "pointermove", to);
      await triggerEvent(handle(), "pointerup", to);

      assert
        .dom(".ProseMirror > ul > li")
        .exists({ count: 1 }, "the item leaves the outer list level");
      assert
        .dom(".ProseMirror > ul > li > ul > li")
        .exists({ count: 2 }, "the item joins the nested list");
      assert.strictEqual(
        editor.value,
        "* Parent\n  * Nested\n  * Sibling",
        "the item keeps its content while becoming nested"
      );
    });

    test("the pointer's row wins when the browser places the caret on the next line", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_LEVEL_DOC);
      const { view } = editor;
      const nested = find(".ProseMirror > ul > li > ul > li");
      const sibling = findAll(".ProseMirror > ul > li")[1];
      sinon
        .stub(view, "posAtCoords")
        .returns({ pos: view.posAtDOM(sibling, 0) });
      await dragOnto(view, sibling, nested, { after: true });
      assert.strictEqual(
        editor.value,
        "* Parent\n  * Nested\n  * Sibling",
        "dropping just inside the nested item keeps that depth"
      );
    });

    test("a list item cannot be dropped into its own descendants", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_LEVEL_DOC);
      const { view } = editor;
      const parent = find(".ProseMirror > ul > li");
      const nested = find(".ProseMirror > ul > li > ul > li");

      await hoverElement(view, parent);
      stubPointerCapture(handle());

      const targetBounds = nested.getBoundingClientRect();
      const from = {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      };
      const to = {
        pointerId: 1,
        clientX: targetBounds.left + 5,
        clientY: targetBounds.top + 1,
      };
      await triggerEvent(handle(), "pointerdown", from);
      await triggerEvent(handle(), "pointermove", to);

      assert
        .dom(".composer-drag-handle__drop-indicator")
        .doesNotHaveClass(
          "--visible",
          "an impossible recursive destination is not offered"
        );

      await triggerEvent(handle(), "pointerup", to);

      assert.strictEqual(
        editor.value,
        NESTED_LEVEL_DOC,
        "the document remains unchanged"
      );
    });

    test("pressing and releasing the handle does not move the block", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);

      await hoverBlock(editor.view, 0);
      stubPointerCapture(handle());
      await triggerEvent(handle(), "pointerdown", {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      });
      await triggerEvent(handle(), "pointerup", {
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      });

      assert.strictEqual(editor.value, DOC, "a click is not treated as a drag");
    });

    test("an inactive handle is hidden from assistive technology", async function (assert) {
      await setupRichEditor(assert, DOC);

      assert.dom(".composer-drag-handle").hasAria("label");
      assert.dom(".composer-drag-handle").doesNotHaveAttribute("hidden");
      assert
        .dom(".composer-drag-handle")
        .hasAttribute(
          "aria-hidden",
          "true",
          "it is not an action without a target"
        );
    });

    test("the desktop handle does not follow the caret", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);

      editor.view.focus();
      await settled();

      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass(
          "--visible",
          "focusing a block does not reveal its handle"
        );
      assert
        .dom(".composer-drag-handle")
        .hasAttribute("tabindex", "-1", "the hidden handle is not a tab stop");
      assert
        .dom(".ProseMirror")
        .hasAttribute(
          "aria-keyshortcuts",
          "Alt+Enter Shift+F10",
          "the focused editor advertises its action-menu shortcuts"
        );
    });

    test("the first iOS focus shows the handle once the editor returns onscreen", async function (assert) {
      const capabilities = this.owner.lookup("service:capabilities");
      sinon.stub(capabilities, "touchFirst").get(() => true);
      sinon.stub(capabilities, "isIOS").value(true);
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;

      // Model focusOffScreen without depending on animation frame timing.
      view.dom.style.transform = "translateY(-99999px)";
      await triggerEvent(view.dom, "click");
      assert.dom(handle()).doesNotHaveClass("--visible");

      view.dom.style.transform = "";
      await waitFor(".composer-drag-handle.--visible");
      assert.dom(handle()).hasClass("--visible", "no second tap needed");
    });

    test("a touch-first editor keeps the current block's handle available", async function (assert) {
      sinon
        .stub(this.owner.lookup("service:capabilities"), "touchFirst")
        .get(() => true);

      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      view.focus();
      await settled();
      view.dispatch(view.state.tr.insertText("x"));
      await settled();
      assert
        .dom(handle())
        .doesNotHaveClass("--visible", "typing clears the touch grip");
      const other = view.dom.children[1].getBoundingClientRect();
      await triggerEvent(view.dom, "pointermove", {
        pointerType: "touch",
        clientX: other.left + 5,
        clientY: other.top + 3,
      });
      assert
        .dom(handle())
        .doesNotHaveClass(
          "--visible",
          "scrolling a finger across text does not retarget the grip"
        );
      await triggerEvent(view.dom, "click");
      await waitFor(".composer-drag-handle.--visible");

      assert
        .dom(".composer-drag-handle")
        .hasClass("--touch", "the handle uses its in-editor touch placement");
      assert
        .dom(".composer-drag-handle")
        .hasClass(
          "--visible",
          "tapping into a block reveals its action handle"
        );
      assert
        .dom(".composer-drag-handle")
        .hasAttribute("tabindex", "0", "the touch handle remains actionable");
    });

    test("a touch handle mirrors its placement in RTL", async function (assert) {
      sinon
        .stub(this.owner.lookup("service:capabilities"), "touchFirst")
        .get(() => true);

      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      view.dom.style.direction = "rtl";
      sinon.stub(handle(), "offsetWidth").get(() => 20);

      await hoverBlock(view, 0);

      assert.strictEqual(
        parseFloat(handle().style.left),
        local({
          left: view.dom.getBoundingClientRect().left + 6,
        }).left,
        "the touch handle uses the physical left edge away from RTL text"
      );
    });

    test("clicking the handle opens its node actions", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });

      await hoverBlock(editor.view, 0);
      await click(".composer-drag-handle");
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');

      assert
        .dom(".composer-node-menu__duplicate")
        .exists("the duplicate action is rendered");
      assert
        .dom(".composer-node-menu__delete")
        .exists("the delete action is rendered");
      assert
        .dom(".composer-drag-handle")
        .hasAttribute(
          "aria-expanded",
          "true",
          "the disclosure state is exposed"
        );
      assert
        .dom('.fk-d-menu[data-identifier="composer-node-menu"]')
        .hasAttribute("role", "none", "the button list has no dialog wrapper");
    });

    test("formatting keeps inline marks and the current level costs no undo step", async function (assert) {
      const original = "Before\n\nA **bold** idea";
      const [editor] = await setupRichEditor(assert, original, {
        withMenus: true,
      });
      const { view } = editor;
      await hoverBlock(view, 1);
      await click(".composer-drag-handle");
      await waitFor(".composer-node-menu__heading");
      const focusHandle = sinon.spy(handle(), "focus");
      await click(".composer-node-menu__heading");
      assert.false(
        focusHandle.called,
        "closing skips the handle on the way back to the editor"
      );
      assert.dom(view.dom).isFocused();

      assert.strictEqual(editor.value, "Before\n\n## A **bold** idea");
      assert.strictEqual(
        view.state.selection.$head.parent.type.name,
        "heading"
      );

      await triggerKeyEvent(view.dom, "keydown", "Enter", { altKey: true });
      await waitFor(".composer-node-menu__heading-2");
      assert
        .dom(".composer-node-menu__heading-2")
        .hasAttribute("aria-pressed", "true");
      assert.dom(".composer-node-menu__heading-2 .d-icon-check").exists();
      await click(".composer-node-menu__heading-2");
      undo(view.state, view.dispatch);
      await settled();
      assert.strictEqual(editor.value, original);
    });

    test("Alt+Enter opens the current block's node actions", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });

      editor.view.focus();
      await settled();
      await triggerKeyEvent(editor.view.dom, "keydown", "Enter", {
        altKey: true,
      });
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');

      assert
        .dom(".composer-node-menu__duplicate")
        .exists("the focused block's menu opens without a pointer");
    });

    test("Escape returns typing to the caret after opening block actions", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      const { view } = editor;
      view.dispatch(
        view.state.tr.setSelection(TextSelection.create(view.state.doc, 6))
      );
      view.focus();
      await triggerKeyEvent(view.dom, "keydown", "Enter", { altKey: true });
      await waitFor(".composer-node-menu__duplicate");
      await triggerKeyEvent(
        ".composer-node-menu__duplicate",
        "keydown",
        "Escape"
      );
      await waitUntil(() => !find(".composer-node-menu__duplicate"));
      view.dispatch(view.state.tr.insertText("!"));
      assert.strictEqual(
        view.state.doc.firstChild.textContent,
        "First! paragraph.",
        "typing continues at the original caret"
      );
    });

    test("Alt+Enter follows the caret instead of the pointer", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      const { view } = editor;
      let thirdParagraphPos;

      await hoverBlock(view, 0);
      view.state.doc.descendants((node, pos) => {
        if (node.textContent === "Third paragraph.") {
          thirdParagraphPos = pos;
        }
      });
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, thirdParagraphPos + 1)
        )
      );
      view.focus();
      await settled();

      await triggerKeyEvent(view.dom, "keydown", "Enter", { altKey: true });
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');

      assert.strictEqual(
        view.state.selection.node.textContent,
        "Third paragraph.",
        "keyboard actions target the block containing the caret"
      );
    });

    test("a list in a quote offers both containers without changing the text", async function (assert) {
      const [editor] = await setupRichEditor(
        assert,
        "> * First\n> * Second\n\nAfter",
        { withMenus: true }
      );
      const { view } = editor;
      const original = view.state.doc;
      const item = view.dom.querySelector("blockquote li:last-child");
      await hoverElement(view, item);
      await click(handle());
      await waitFor(".composer-node-menu__select-list");
      assert.dom(".composer-node-menu__select-quote").exists();
      await click(".composer-node-menu__select-list");
      assert.strictEqual(view.state.selection.node.type.name, "bullet_list");
      assert.strictEqual(view.state.selection.node.childCount, 2);

      await hoverElement(view, item);
      await click(handle());
      await waitFor(".composer-node-menu__select-quote");
      assert
        .dom(".composer-node-menu__select-list")
        .doesNotExist("the grip holds the selected list");
      await click(".composer-node-menu__select-quote");
      assert.strictEqual(view.state.selection.node, original.firstChild);
      assert.strictEqual(view.state.doc, original);

      await triggerKeyEvent(view.dom, "keydown", "Enter", { altKey: true });
      await waitFor(".composer-node-menu__move-down");
      await click(".composer-node-menu__move-down");
      assert.strictEqual(
        view.state.doc.child(1),
        original.firstChild,
        "the entire quote moves together"
      );
    });

    test("an inner item can select its outer list directly", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC, {
        withMenus: true,
      });
      const { view } = editor;
      const list = view.state.doc.firstChild;
      await hoverElement(view, view.dom.querySelector("li li"));
      await click(handle());
      await waitFor(".composer-node-menu__select-outer-list");
      await click(".composer-node-menu__select-outer-list");
      assert.strictEqual(view.state.selection.node, list);
      assert.strictEqual(view.state.selection.from, 0);
      assert.dom(".ProseMirror > ul").hasClass("ProseMirror-selectednode");
    });

    test("Alt+Enter targets the current nested list item", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC, {
        withMenus: true,
      });
      const { view } = editor;
      let nestedPos;

      view.state.doc.descendants((node, pos) => {
        if (
          node.type.name === "list_item" &&
          node.textContent === "Second nested"
        ) {
          nestedPos = pos;
        }
      });
      view.dispatch(
        view.state.tr.setSelection(
          TextSelection.create(view.state.doc, nestedPos + 2)
        )
      );
      view.focus();
      await settled();
      await triggerKeyEvent(view.dom, "keydown", "Enter", { altKey: true });
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');

      assert
        .dom(".composer-node-menu__move-up")
        .exists("the nested item's previous-sibling action is available");
      assert
        .dom(".composer-node-menu__move-down")
        .doesNotExist("the outer list's next-root-block action is not used");
      assert.strictEqual(
        view.state.selection.node.textContent,
        "Second nested",
        "the nested list item becomes the node selection"
      );
    });

    test("Alt+Enter targets a top-level NodeSelection", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      const { view } = editor;
      view.dispatch(
        view.state.tr.setSelection(NodeSelection.create(view.state.doc, 0))
      );
      await settled();

      await triggerKeyEvent(view.dom, "keydown", "Enter", { altKey: true });
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');

      assert
        .dom(".composer-node-menu__duplicate")
        .exists("the selected top-level block's menu opens");
      assert.strictEqual(view.state.selection.from, 0);
    });

    test("a menu that resolves after teardown is destroyed", async function (assert) {
      let resolveMenu;
      let showCalls = 0;
      const lateMenu = { destroy: sinon.spy(), expanded: true };
      this.owner.register(
        "service:menu",
        class DeferredMenuService extends Service {
          close() {}

          show() {
            showCalls++;
            return new Promise((resolve) => {
              resolveMenu = resolve;
            });
          }
        }
      );
      const [editor] = await setupRichEditor(assert, DOC);

      await hoverBlock(editor.view, 0);
      handle().click();
      await waitUntil(() => showCalls === 1);
      await clearRender();

      resolveMenu(lateMenu);
      await settled();

      assert.true(
        lateMenu.destroy.calledOnce,
        "a late FloatKit instance cannot outlive the editor"
      );
    });

    test("plugins can register node actions that appear and run", async function (assert) {
      let runs = 0;

      withPluginApi((api) => {
        api.registerRichEditorExtension({
          nodeActions: {
            paragraph: () => [
              {
                label: "Test plugin action",
                className: "composer-node-menu__test-plugin-action",
                action: () => runs++,
              },
            ],
          },
        });
      });

      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      await hoverBlock(editor.view, 0);
      await click(".composer-drag-handle");
      await waitFor(".composer-node-menu__test-plugin-action");
      await click(".composer-node-menu__test-plugin-action");

      assert.strictEqual(runs, 1, "the plugin action runs from the real menu");
    });

    test("a disabled editor exposes no actionable handle", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, {
        disabled: true,
        withMenus: true,
      });

      assert.false(editor.view.editable);
      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass(
          "--visible",
          "read-only content has no handle chrome"
        );
      assert.dom(".composer-drag-handle").hasAttribute("tabindex", "-1");

      handle().dispatchEvent(new MouseEvent("click", { bubbles: true }));
      nodeActionsFor("paragraph", firstBlock(editor.view))
        .find((item) => item.className === "composer-node-menu__duplicate")
        .action();
      await settled();

      assert
        .dom('.fk-d-menu[data-identifier="composer-node-menu"]')
        .doesNotExist("a synthetic click cannot open actions");
      assert.strictEqual(editor.value, DOC);
    });

    test("dragging stays in the block rail and marks the insertion point", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 0);
      stubPointerCapture(handle());

      const beforeLeft = handle().style.left;
      const beforeTop = handle().style.top;
      const last = view.dom.children[2].getBoundingClientRect();
      await triggerEvent(handle(), "pointerdown", {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      });
      await triggerEvent(handle(), "pointermove", {
        pointerId: 1,
        clientX: last.right - 5,
        clientY: last.bottom - 2,
      });

      assert.true(
        view.state.selection instanceof NodeSelection,
        "the block itself is selected, not a cursor inside it"
      );
      assert.strictEqual(
        view.state.selection.node.textContent,
        "First paragraph.",
        "and it is the block the handle belonged to"
      );

      assert.dom(".composer-drag-handle").hasClass("is-dragging");
      assert.strictEqual(
        handle().style.left,
        beforeLeft,
        "the handle remains in its horizontal rail"
      );
      assert.notStrictEqual(
        handle().style.top,
        beforeTop,
        "the handle follows the pointer vertically"
      );
      assert
        .dom(".composer-drag-handle__drop-indicator")
        .hasClass("--visible", "a full-width insertion marker is shown");
    });

    test("canceling a drag clears the editor's drag state", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 0);
      stubPointerCapture(handle());
      await triggerEvent(handle(), "pointerdown", {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      });
      await triggerEvent(handle(), "pointermove", {
        pointerId: 1,
        clientX: 40,
        clientY: 40,
      });
      await triggerEvent(handle(), "pointercancel", {
        pointerId: 1,
        clientX: 40,
        clientY: 40,
      });

      assert
        .dom(".composer-drag-handle__preview")
        .doesNotExist("cancel clears the preview");
      assert.true(
        view.state.selection instanceof TextSelection,
        "cancel restores the text selection"
      );
      assert
        .dom(".ProseMirror")
        .doesNotHaveClass("is-dragging-block", "the editor leaves drag mode");
      assert
        .dom(".composer-drag-handle__drop-indicator")
        .doesNotHaveClass("--visible", "the insertion marker is cleared");
    });

    test("teardown during a drag clears the editor's drag state", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      const editorDom = view.dom;

      await hoverBlock(view, 0);
      stubPointerCapture(handle());
      await triggerEvent(handle(), "pointerdown", {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      });
      await triggerEvent(handle(), "pointermove", {
        pointerId: 1,
        clientX: 40,
        clientY: 40,
      });
      assert.true(editorDom.classList.contains("is-dragging-block"));

      await clearRender();

      assert.false(
        editorDom.classList.contains("is-dragging-block"),
        "the detached editor does not retain external drag state"
      );
    });

    test("dragging at an edge scrolls and drops at the new position", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      const scrollport = view.dom.parentElement;
      const first = view.dom.children[0];
      const third = view.dom.children[2];
      let thirdPos;
      let scrollTop = 0;

      view.state.doc.descendants((node, pos) => {
        if (node.textContent === "Third paragraph.") {
          thirdPos = pos;
        }
      });

      scrollport.style.overflowY = "auto";
      sinon.stub(scrollport, "scrollHeight").get(() => 300);
      sinon.stub(scrollport, "clientHeight").get(() => 100);
      sinon.stub(scrollport, "clientTop").get(() => 0);
      sinon
        .stub(scrollport, "scrollTop")
        .get(() => scrollTop)
        .set((value) => (scrollTop = Math.min(value, 64)));
      sinon.stub(scrollport, "getBoundingClientRect").returns({
        top: 0,
        right: 200,
        bottom: 100,
        left: 0,
        width: 200,
        height: 100,
      });
      sinon.stub(view.dom, "getBoundingClientRect").returns({
        top: 0,
        right: 200,
        bottom: 200,
        left: 0,
        width: 200,
        height: 200,
      });
      sinon.stub(first, "getBoundingClientRect").returns({
        top: 8,
        right: 200,
        bottom: 32,
        left: 0,
        width: 200,
        height: 24,
      });
      sinon.stub(third, "getBoundingClientRect").callsFake(() => ({
        top: 140 - scrollTop,
        right: 200,
        bottom: 164 - scrollTop,
        left: 0,
        width: 200,
        height: 24,
      }));
      sinon.stub(handle(), "offsetHeight").get(() => 24);
      sinon
        .stub(view, "posAtCoords")
        .onFirstCall()
        .returns({ pos: 1 })
        .returns({ pos: thirdPos + 1 });

      await hoverBlock(view, 0);
      stubPointerCapture(handle());
      const point = { pointerId: 1, clientX: 20, clientY: 99 };
      await triggerEvent(handle(), "pointerdown", {
        ...point,
        button: 0,
        clientY: 80,
      });
      await triggerEvent(handle(), "pointermove", point);
      await waitUntil(() => scrollTop === 64);

      assert.strictEqual(
        parseFloat(find(".composer-drag-handle__drop-indicator").style.top),
        local({ top: 100 }).top,
        "the indicator follows content while the pointer stays still"
      );

      await triggerEvent(handle(), "pointerup", point);

      assert.strictEqual(
        editor.value,
        "Second paragraph.\n\nThird paragraph.\n\nFirst paragraph.",
        "release uses the destination revealed by autoscroll"
      );
    });

    test("dropping it puts the block in its new place", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 0);
      stubPointerCapture(handle());

      const last = view.dom.children[2].getBoundingClientRect();
      const from = {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      };
      const to = {
        pointerId: 1,
        clientX: last.left + 5,
        clientY: last.bottom - 2,
      };
      await triggerEvent(handle(), "pointerdown", from);
      await triggerEvent(handle(), "pointermove", to);
      assert
        .dom(".composer-drag-handle__drop-indicator")
        .hasClass("--visible", "the destination is visible before dropping");
      await triggerEvent(handle(), "pointerup", to);

      assert.false(
        editor.value.startsWith("First paragraph."),
        "the dragged block is no longer where it started"
      );
      assert.true(
        editor.value.includes("First paragraph."),
        "and it was moved rather than lost"
      );
      assert
        .dom(".composer-drag-handle__drop-indicator")
        .doesNotHaveClass("--visible", "the destination clears after dropping");
    });

    test("drag, typing and undo keep the caret in the text", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      view.dispatch(
        view.state.tr.setSelection(TextSelection.create(view.state.doc, 6))
      );
      await dragOnto(view, view.dom.children[0], view.dom.children[2], {
        after: true,
      });
      view.dispatch(view.state.tr.insertText("!"));
      assert.strictEqual(
        view.state.doc.lastChild.textContent,
        "First! paragraph.",
        "typing edits the moved block in place"
      );
      undo(view.state, view.dispatch);
      assert.strictEqual(
        view.state.doc.lastChild.textContent,
        "First paragraph.",
        "undo removes only the typing"
      );
      undo(view.state, view.dispatch);
      assert.strictEqual(
        view.state.doc.firstChild.textContent,
        "First paragraph.",
        "one more undo puts the paragraph back"
      );
      assert.strictEqual(
        view.state.selection.head,
        6,
        "undo restores the pre-drag caret"
      );
      redo(view.state, view.dispatch);
      await settled();
      assert.strictEqual(
        view.state.doc.lastChild.textContent,
        "First paragraph.",
        "redo restores the move"
      );
      assert.strictEqual(
        view.state.selection.$cursor?.parent,
        view.state.doc.lastChild,
        "redo leaves a caret inside the moved paragraph"
      );
    });

    test("dragging past the side of the composer withdraws the drop", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      await hoverBlock(view, 0);
      stubPointerCapture(handle());
      const last = view.dom.children[2].getBoundingClientRect();
      const to = {
        pointerId: 1,
        clientX: view.dom.getBoundingClientRect().right + 100,
        clientY: last.bottom - 2,
      };
      await triggerEvent(handle(), "pointerdown", {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      });
      await triggerEvent(handle(), "pointermove", to);
      assert
        .dom(".composer-drag-handle__preview")
        .hasClass("--inactive", "the preview dims outside the editor");
      assert
        .dom(".composer-drag-handle__drop-indicator")
        .doesNotHaveClass("--visible", "no drop is offered outside");
      await triggerEvent(handle(), "pointerup", to);
      assert.strictEqual(
        editor.value,
        DOC,
        "releasing beside the composer cancels the drag"
      );
    });

    test("disabling the editor during a drag cancels the gesture", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      await hoverBlock(view, 0);
      stubPointerCapture(handle());
      const last = view.dom.children[2].getBoundingClientRect();
      const to = {
        pointerId: 1,
        clientX: last.left + 5,
        clientY: last.bottom - 2,
      };
      await triggerEvent(handle(), "pointerdown", {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      });
      await triggerEvent(handle(), "pointermove", to);
      view.setProps({ editable: () => false });
      await triggerEvent(handle(), "pointerup", to);
      assert
        .dom(".composer-drag-handle__preview")
        .doesNotExist("the preview disappears");
      assert.strictEqual(
        editor.value,
        DOC,
        "a read-only editor rejects the pending move"
      );
    });

    test("a block can be dragged upward", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 2);
      stubPointerCapture(handle());

      const first = view.dom.children[0].getBoundingClientRect();
      const from = {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 80,
      };
      const to = {
        pointerId: 1,
        clientX: first.left + 5,
        clientY: first.top + 1,
      };
      await triggerEvent(handle(), "pointerdown", from);
      await triggerEvent(handle(), "pointermove", to);
      await triggerEvent(handle(), "pointerup", to);

      assert.true(
        editor.value.startsWith("Third paragraph.\n\nFirst paragraph."),
        "the last block is moved before the first"
      );
    });

    test("dropping outside the editor does not move the block", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 0);
      stubPointerCapture(handle());

      const editorBounds = view.dom.getBoundingClientRect();
      const from = {
        button: 0,
        pointerId: 1,
        clientX: 20,
        clientY: 20,
      };
      const outside = {
        pointerId: 1,
        clientX: editorBounds.left + 5,
        clientY: editorBounds.bottom + 50,
      };
      await triggerEvent(handle(), "pointerdown", from);
      await triggerEvent(handle(), "pointermove", outside);
      await triggerEvent(handle(), "pointerup", outside);

      assert.strictEqual(editor.value, DOC);
    });

    test("a list item dropped outside its list leaves the list", async function (assert) {
      const [editor] = await setupRichEditor(
        assert,
        "First paragraph.\n\n* One\n* Two\n\nLast paragraph."
      );
      const { view } = editor;

      await dragOnto(
        view,
        find(".ProseMirror > ul > li"),
        view.dom.children[2]
      );

      assert.strictEqual(
        editor.value,
        "First paragraph.\n\n* Two\n\nOne\n\nLast paragraph.",
        "it becomes a paragraph where it was dropped"
      );
    });

    test("a list's only item takes the list with it when it leaves", async function (assert) {
      const [editor] = await setupRichEditor(assert, "* Only\n\nAfter");
      const { view } = editor;

      await dragOnto(
        view,
        find(".ProseMirror > ul > li"),
        view.dom.children[1],
        {
          after: true,
        }
      );

      assert.strictEqual(editor.value, "After\n\nOnly");
    });

    test("a paragraph dropped between list items becomes one", async function (assert) {
      const [editor] = await setupRichEditor(
        assert,
        "* One\n* Two\n\nParagraph"
      );
      const { view } = editor;

      await dragOnto(
        view,
        view.dom.children[1],
        findAll(".ProseMirror > ul > li")[1]
      );

      assert.strictEqual(editor.value, "* One\n* Paragraph\n* Two");
    });

    test("the lower half of an item with its own list drops among its items", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;
      const parentRow = find(".ProseMirror > ul > li > p");

      await dragOnto(view, view.dom.children[1], parentRow, { after: true });

      assert.strictEqual(
        editor.value,
        "* Parent\n  * Last paragraph.\n  * First nested\n  * Second nested",
        "below the middle of the parent's own line is its first child"
      );
    });

    test("the upper half of an item with its own list drops before it", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;
      const parentRow = find(".ProseMirror > ul > li > p");

      await dragOnto(view, view.dom.children[1], parentRow);

      assert.strictEqual(
        editor.value,
        "* Last paragraph.\n* Parent\n  * First nested\n  * Second nested"
      );
    });

    test("a block a list cannot hold lands beside the list", async function (assert) {
      const [editor] = await setupRichEditor(
        assert,
        "* One\n* Two\n\n## Heading"
      );
      const { view } = editor;

      await dragOnto(
        view,
        view.dom.children[1],
        find(".ProseMirror > ul > li")
      );

      assert.strictEqual(editor.value, "## Heading\n\n* One\n* Two");
    });

    test("dropping a list item where it already is does not evict it", async function (assert) {
      const doc = "* One\n* Two\n\nParagraph";
      const [editor] = await setupRichEditor(assert, doc);
      const { view } = editor;
      const items = findAll(".ProseMirror > ul > li");

      await dragOnto(view, items[0], items[1]);

      assert.strictEqual(editor.value, doc);
    });

    test("after an edit above it, the hovered block is still the one acted on", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      const { view } = editor;

      await hoverBlock(view, 2);

      // What a resolving onebox or a finished upload does to the document
      // between the pointer arriving and the menu being used.
      view.dispatch(view.state.tr.insertText("Prefixed. ", 1));
      await settled();

      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--visible", "the handle steps aside for the edit");

      await hoverElement(view, view.dom.children[2], { nudge: 3 });
      await click(".composer-drag-handle");
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');

      assert.strictEqual(
        view.state.selection.node.textContent,
        "Third paragraph.",
        "the block under the pointer is the one selected"
      );

      await click(".composer-node-menu__delete");

      assert.true(
        editor.value.startsWith("Prefixed. First paragraph."),
        `the edited block is untouched, got: ${editor.value.slice(0, 40)}`
      );
      assert.false(
        editor.value.includes("Third paragraph."),
        "and the hovered block is the one deleted"
      );
    });

    test("an edit above the dragged block moves the drop with it", async function (assert) {
      const [editor] = await setupRichEditor(
        assert,
        "Alpha one\n\nBravo two\n\nCharlie three"
      );
      const { view } = editor;

      await hoverBlock(view, 2);
      stubPointerCapture(handle());
      const firstBounds = view.dom.children[0].getBoundingClientRect();
      const from = { button: 0, pointerId: 1, clientX: 20, clientY: 80 };
      const to = {
        pointerId: 1,
        clientX: firstBounds.left + 5,
        clientY: firstBounds.top + 1,
      };
      await triggerEvent(handle(), "pointerdown", from);
      await triggerEvent(handle(), "pointermove", to);

      // The gesture is under way and holding the block it picked up.
      view.dispatch(view.state.tr.insertText("Prefixed. ", 1));
      await settled();

      await triggerEvent(handle(), "pointermove", to);
      await triggerEvent(handle(), "pointerup", to);

      assert.strictEqual(
        editor.value,
        "Charlie three\n\nPrefixed. Alpha one\n\nBravo two",
        "the dragged block lands above the edited one, which keeps its text"
      );
    });

    test("an edit closes an open menu rather than letting it act", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      const { view } = editor;

      await hoverBlock(view, 0);
      await click(".composer-drag-handle");
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');

      view.dispatch(view.state.tr.insertText("Prefixed. ", 1));
      await settled();

      assert
        .dom('.fk-d-menu[data-identifier="composer-node-menu"]')
        .doesNotExist("the menu closes with the document it described");
    });

    // float-kit does not mount in a rendering test, so what is covered here is
    // the registry the handle's menu is built from, and that its entries work.
    test("the registry offers the shared actions to any block", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const target = firstBlock(editor.view);

      assert.deepEqual(
        classNames(nodeActionsFor("paragraph", target)),
        [
          "composer-node-menu__heading",
          "---",
          "composer-node-menu__move-down",
          "composer-node-menu__duplicate",
          "---",
          "composer-node-menu__delete",
        ],
        "a plain block gets its conversions, then movement and shared actions"
      );
    });

    test("a node whose attributes must be unique is not offered a copy", async function (assert) {
      withPluginApi((api) => {
        api.registerRichEditorExtension({
          nodeSpec: {
            unique_block: {
              content: "inline*",
              group: "block",
              duplicable: false,
              parseDOM: [{ tag: "div.unique-block" }],
              toDOM: () => ["div", { class: "unique-block" }, 0],
            },
          },
          serializeNode: {
            unique_block(state, node) {
              state.renderInline(node);
              state.closeBlock(node);
            },
          },
        });
      });
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      const unique = view.state.schema.nodes.unique_block.create(
        null,
        view.state.schema.text("Only one of these")
      );
      view.dispatch(view.state.tr.replaceWith(0, 18, unique));
      await settled();

      assert.deepEqual(
        classNames(nodeActionsFor("unique_block", firstBlock(view))),
        ["composer-node-menu__move-down", "---", "composer-node-menu__delete"],
        "the copy is withheld while the rest of the shared set stands"
      );
    });

    test("duplicate copies the block", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const items = nodeActionsFor("paragraph", firstBlock(editor.view));

      items.find((i) => i.className?.endsWith("duplicate")).action();
      await settled();

      assert.true(
        editor.value.startsWith("First paragraph.\n\nFirst paragraph."),
        `copied it in place, got: ${editor.value.slice(0, 40)}`
      );
    });

    test("typing after Duplicate edits the copy and leaves the original intact", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      const { view } = editor;
      view.dispatch(
        view.state.tr.setSelection(TextSelection.create(view.state.doc, 6))
      );
      await hoverBlock(view, 0);
      await click(".composer-drag-handle");
      await waitFor(".composer-node-menu__duplicate");
      await click(".composer-node-menu__duplicate");
      view.dispatch(view.state.tr.insertText("!"));
      assert.strictEqual(
        view.state.doc.firstChild.textContent,
        "First paragraph.",
        "the source stays intact"
      );
      assert.strictEqual(
        view.state.doc.child(1).textContent,
        "First! paragraph.",
        "the caret follows the copy"
      );
      undo(view.state, view.dispatch);
      assert.strictEqual(
        view.state.doc.childCount,
        4,
        "undoing typing keeps the copy"
      );
      undo(view.state, view.dispatch);
      assert.strictEqual(
        view.state.doc.childCount,
        3,
        "the next undo removes the duplicate"
      );
      assert.strictEqual(
        view.state.selection.head,
        6,
        "the original caret is restored"
      );
    });

    test("delete removes the block", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const items = nodeActionsFor("paragraph", firstBlock(editor.view));

      items.find((i) => i.className === "composer-node-menu__delete").action();
      await settled();

      assert.false(editor.value.includes("First paragraph."));
      assert.true(editor.value.startsWith("Second paragraph."));
    });

    test("move down reorders a block without a pointer", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const items = nodeActionsFor("paragraph", firstBlock(editor.view));

      items.find((i) => i.className?.endsWith("move-down")).action();
      await settled();

      assert.true(
        editor.value.startsWith("Second paragraph.\n\nFirst paragraph.")
      );
      assert.true(
        editor.view.state.selection instanceof TextSelection,
        "the writer can resume typing"
      );
      assert.strictEqual(
        editor.view.state.selection.$head.parent.textContent,
        "First paragraph.",
        "the caret follows the moved paragraph"
      );
    });

    test("nested item actions are scoped to their sibling list", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;
      let target;

      view.state.doc.descendants((node, pos) => {
        if (
          node.type.name === "list_item" &&
          node.textContent === "First nested"
        ) {
          target = { node, pos, view, pluginParams: {} };
        }
      });

      const items = nodeActionsFor("list_item", target);
      items.find((item) => item.className?.endsWith("move-down")).action();
      await settled();

      assert.true(
        editor.value.indexOf("* Second nested") <
          editor.value.indexOf("* First nested"),
        "the action reorders nested siblings without moving the outer list"
      );
      assert.true(
        editor.value.startsWith("* Parent"),
        "the outer list item stays in place"
      );
    });

    test("a list item's menu toggles the spacing of its own list", async function (assert) {
      const [editor] = await setupRichEditor(assert, NESTED_DOC);
      const { view } = editor;
      const itemTarget = (text) => {
        let target;
        view.state.doc.descendants((node, pos) => {
          if (
            node.type.name === "list_item" &&
            node.firstChild.textContent === text
          ) {
            target = { node, pos, view, pluginParams: {} };
          }
        });
        return target;
      };
      const compact = (text) =>
        nodeActionsFor("list_item", itemTarget(text)).find((item) =>
          item.className?.endsWith("compact-list")
        );

      assert.true(
        compact("First nested").active,
        "a list written without blank lines is offered as compact"
      );
      assert.deepEqual(
        classNames(nodeActionsFor("list_item", itemTarget("First nested"))),
        [
          "composer-node-menu__bullet-list",
          "composer-node-menu__ordered-list",
          "composer-node-menu__compact-list",
          "---",
          "composer-node-menu__move-down",
          "composer-node-menu__duplicate",
          "---",
          "composer-node-menu__delete",
        ],
        "the list's own actions lead the shared set"
      );

      compact("First nested").action();
      await settled();

      assert.strictEqual(
        editor.value,
        "* Parent\n  * First nested\n\n  * Second nested\n\nLast paragraph.",
        "only the nested list gains the blank lines"
      );
      assert.false(
        compact("First nested").active,
        "and its item now offers to compact it again"
      );
      assert.true(
        compact("Parent").active,
        "while the outer list is unchanged"
      );

      compact("Second nested").action();
      await settled();

      assert.strictEqual(editor.value, NESTED_DOC, "the toggle round-trips");
    });

    test("a whole list's menu toggles its spacing", async function (assert) {
      const [editor] = await setupRichEditor(assert, "1. One\n2. Two");
      const { view } = editor;
      const target = firstBlock(view);

      assert.strictEqual(target.node.type.name, "ordered_list");

      nodeActionsFor("ordered_list", target)
        .find((item) => item.className?.endsWith("compact-list"))
        .action();
      await settled();

      assert.strictEqual(editor.value, "1. One\n\n2. Two");
    });

    test("a list's menu switches it between bulleted and numbered", async function (assert) {
      const [editor] = await setupRichEditor(assert, "* One\n* Two");
      const { view } = editor;
      const actions = () => nodeActionsFor("bullet_list", firstBlock(view));
      const byName = (name) =>
        nodeActionsFor(firstBlock(view).node.type.name, firstBlock(view)).find(
          (item) => item.className?.endsWith(name)
        );

      assert.true(byName("bullet-list").active, "the current type is marked");
      assert.false(byName("ordered-list").active);

      byName("ordered-list").action();
      await settled();

      assert.strictEqual(
        editor.value,
        "1. One\n2. Two",
        "the items are kept and renumbered"
      );
      assert.strictEqual(firstBlock(view).node.type.name, "ordered_list");
      assert.true(byName("ordered-list").active);
      assert.true(
        byName("compact-list").active,
        "and the spacing survives the change of type"
      );

      byName("bullet-list").action();
      await settled();

      assert.strictEqual(
        editor.value,
        "* One\n* Two",
        "the switch round-trips"
      );
      assert.strictEqual(
        actions().length,
        3 + 1 + 4,
        "list actions, divider, shared"
      );
    });

    test("a paragraph's menu turns it into a heading and back", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;
      const byName = (name) =>
        nodeActionsFor(firstBlock(view).node.type.name, firstBlock(view)).find(
          (item) => item.className?.endsWith(name)
        );

      assert.deepEqual(
        classNames(nodeActionsFor("paragraph", firstBlock(view))).slice(0, 2),
        ["composer-node-menu__heading", "---"],
        "a paragraph offers a single heading conversion, not every level"
      );

      byName("heading").action();
      await settled();

      assert.true(
        editor.value.startsWith("## First paragraph.\n\nSecond paragraph."),
        `the block becomes a heading, got: ${editor.value.slice(0, 40)}`
      );
      assert.true(byName("heading-2").active, "the new level is marked");
      assert.false(byName("heading-1").active);
      assert.deepEqual(
        classNames(nodeActionsFor("heading", firstBlock(view))).slice(0, 6),
        [
          "composer-node-menu__paragraph",
          "composer-node-menu__heading-1",
          "composer-node-menu__heading-2",
          "composer-node-menu__heading-3",
          "composer-node-menu__heading-4",
          "---",
        ],
        "a heading offers the way back and the other levels"
      );

      byName("paragraph").action();
      await settled();

      assert.strictEqual(editor.value, DOC, "the change round-trips");
    });

    test("the handle stays with its block when the pointer leaves", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 0);
      const top = handle().style.top;

      view.dom.dispatchEvent(
        new PointerEvent("pointerleave", {
          bubbles: false,
          relatedTarget: null,
        })
      );
      await settled();

      assert
        .dom(".composer-drag-handle")
        .hasClass("--visible", "leaving the editor does not dismiss it");
      assert.strictEqual(handle().style.top, top, "nor move it");
    });

    test("the handle changes block only once the pointer settles", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--visible", "nothing is shown before any hover");

      const first = view.dom.children[0].getBoundingClientRect();
      view.dom.dispatchEvent(
        new PointerEvent("pointermove", {
          bubbles: true,
          clientX: first.left + 20,
          clientY: first.top + 6,
        })
      );
      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--visible", "it does not appear on the move itself");

      await settled();
      assert.dom(".composer-drag-handle").hasClass("--visible");
      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--gliding", "it appears in place");
      const top = handle().style.top;

      // Across the third block and out again, without stopping.
      const third = view.dom.children[2].getBoundingClientRect();
      view.dom.dispatchEvent(
        new PointerEvent("pointermove", {
          bubbles: true,
          clientX: third.left + 20,
          clientY: third.top + 6,
        })
      );
      view.dom.dispatchEvent(
        new PointerEvent("pointerleave", {
          bubbles: false,
          relatedTarget: null,
        })
      );
      await settled();

      assert.strictEqual(
        handle().style.top,
        top,
        "a block the pointer only passed over is not picked up"
      );

      await hoverBlock(view, 2);

      assert.notStrictEqual(handle().style.top, top, "resting on it is");
      assert
        .dom(".composer-drag-handle")
        .hasClass("--gliding", "and the handle glides there");
    });

    test("typing hides the handle until the pointer moves", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 0);
      view.dispatch(view.state.tr.insertText("x", 1));
      await settled();

      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--visible", "an edit hides it");

      await hoverBlock(view, 0);

      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass(
          "--visible",
          "content shifting under a pointer at rest does not bring it back"
        );

      await hoverElement(view, view.dom.children[0], { nudge: 3 });

      assert
        .dom(".composer-drag-handle")
        .hasClass("--visible", "moving the pointer does");
    });

    test("scrolling hides the handle until the scroll settles", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 0);
      window.dispatchEvent(new Event("scroll"));

      assert
        .dom(".composer-drag-handle")
        .doesNotHaveClass("--visible", "it steps aside while things move");

      await settled();

      assert
        .dom(".composer-drag-handle")
        .hasClass("--visible", "and returns to the same block afterwards");
    });

    test("the handle follows a block moved from its menu", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      const { view } = editor;

      await hoverBlock(view, 0);
      await click(".composer-drag-handle");
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');
      await click(".composer-node-menu__move-down");

      assert.true(
        editor.value.startsWith("Second paragraph.\n\nFirst paragraph."),
        `the block moved, got: ${editor.value.slice(0, 50)}`
      );
      assert
        .dom(".composer-drag-handle")
        .hasClass("--visible", "the handle is still available");
      const top = handle().style.top;

      await hoverElement(view, view.dom.children[1], { nudge: 3 });

      assert.strictEqual(
        handle().style.top,
        top,
        "and it was already beside the moved block"
      );
    });

    test("a pointer gap keeps the nearest block available", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC);
      const { view } = editor;

      await hoverBlock(view, 0);
      const firstTop = handle().style.top;
      const second = view.dom.children[1].getBoundingClientRect();
      sinon.stub(view, "posAtCoords").returns(null);

      view.dom.dispatchEvent(
        new PointerEvent("pointermove", {
          bubbles: true,
          clientX: second.left,
          clientY: second.top + second.height / 2,
        })
      );
      await settled();

      assert
        .dom(".composer-drag-handle")
        .hasClass("--visible", "the handle remains available in editor gaps");
      assert.notStrictEqual(
        handle().style.top,
        firstTop,
        "the handle resolves to the nearest block"
      );
    });

    test("the keyboard menu can be used again after a move", async function (assert) {
      const [editor] = await setupRichEditor(assert, DOC, { withMenus: true });
      const { view } = editor;
      view.dispatch(
        view.state.tr.setSelection(TextSelection.create(view.state.doc, 2))
      );
      await settled();

      await triggerKeyEvent(view.dom, "keydown", "Enter", { altKey: true });
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');
      await click(".composer-node-menu__move-down");

      assert.true(
        editor.value.startsWith("Second paragraph.\n\nFirst paragraph."),
        `the block moved, got: ${editor.value.slice(0, 50)}`
      );

      await triggerKeyEvent(view.dom, "keydown", "Enter", { altKey: true });
      await waitFor('.fk-d-menu[data-identifier="composer-node-menu"]');

      assert.strictEqual(
        view.state.selection.node.textContent,
        "First paragraph.",
        "the menu opens again for the block that moved"
      );
      assert.dom(".composer-node-menu__move-down").exists();
    });
  }
);
