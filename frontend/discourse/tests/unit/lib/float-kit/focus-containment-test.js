import { module, test } from "qunit";
import sinon from "sinon";
import setupFocusContainment from "discourse/float-kit/components/d-sheet/focus-containment";
import { stubAnimationFrames } from "discourse/tests/helpers/d-sheet-animation";

module("Unit | Lib | float-kit | focus-containment", function (hooks) {
  let root;
  let button;
  let lastFocused;
  let containment;

  hooks.beforeEach(function () {
    root = document.createElement("div");
    root.tabIndex = -1;
    button = document.createElement("button");
    root.append(button);
    document.querySelector("#qunit-fixture").append(root);

    lastFocused = null;
    containment = setupFocusContainment({
      getElementFocusedLast: () => lastFocused,
      rootElements: [root],
      setElementFocusedLast: (element) => (lastFocused = element),
      viewElement: root,
    });
  });

  hooks.afterEach(function () {
    containment.cleanup();
    sinon.restore();
  });

  test.each(
    "focus recovery skips a control that became unavailable",
    ["disabled", "aria-hidden"],
    function (assert, attribute) {
      const next = document.createElement("button");
      const outside = document.createElement("input");
      root.append(next);
      root.after(outside);

      button.focus();
      assert.dom(button).isFocused();
      button.blur();
      button.setAttribute(attribute, "true");
      outside.focus();

      assert.dom(next).isFocused("focus returns to the available control");
    }
  );

  test("focus recovery falls back to the view when no control can take focus", function (assert) {
    const outside = document.createElement("input");
    root.after(outside);
    button.style.visibility = "hidden";

    outside.focus();

    assert.dom(root).isFocused("the view keeps focus inside the sheet");
  });

  test("tabbing past either edge skips controls that cannot take focus", function (assert) {
    const first = document.createElement("button");
    const last = document.createElement("button");
    button.style.visibility = "hidden";
    root.append(first, last, button.cloneNode());
    const [before, after] = containment.guardElements;

    last.focus();
    after.focus();
    assert.dom(first).isFocused("Tab wraps to the first visible button");

    before.focus();
    assert.dom(last).isFocused("Shift+Tab wraps to the last visible button");
  });

  test("wrapping a single tab stop preserves a newer focus choice", function (assert) {
    const frames = stubAnimationFrames();
    const [before, after] = containment.guardElements;
    button.focus();

    after.focus();
    assert.dom(button).isFocused("Tab wraps to the only button");
    before.focus();
    assert.dom(button).isFocused("Shift+Tab wraps to the only button");

    const next = document.createElement("button");
    root.append(next);
    next.focus();
    frames.flush();
    assert.dom(next).isFocused("the next frame leaves the new control focused");
  });

  test("cleanup removes the guards and releases focus", function (assert) {
    const outside = document.createElement("input");
    root.after(outside);
    button.focus();
    containment.cleanup();

    outside.focus();
    assert.dom(outside).isFocused();
    for (const guard of containment.guardElements) {
      assert.false(guard.isConnected);
    }
  });

  test("ignores the temporary DScroll focus clone", function (assert) {
    const clone = document.createElement("input");
    clone.setAttribute("data-d-scroll-clone", "true");
    root.after(clone);
    const focus = sinon.spy(button, "focus");

    clone.dispatchEvent(new FocusEvent("focusin", { bubbles: true }));

    assert.strictEqual(
      lastFocused,
      null,
      "the clone is not recorded as layer focus"
    );
    assert.false(focus.called, "the clone does not trigger focus recovery");
  });
});
