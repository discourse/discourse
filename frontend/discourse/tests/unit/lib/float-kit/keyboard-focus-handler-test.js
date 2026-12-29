import { module, test } from "qunit";
import sinon from "sinon";
import isTextInput from "discourse/float-kit/components/d-scroll/is-text-input";
import KeyboardFocusHandler from "discourse/float-kit/components/d-scroll/keyboard-focus-handler";

module("Unit | Lib | float-kit | keyboard-focus-handler", function (hooks) {
  let view;
  let handler;

  hooks.beforeEach(function () {
    view = {
      safeAreaHandler: {
        getViewBoundsWithBorder: () => ({ top: 0, bottom: 100 }),
      },
      viewElement: document.createElement("div"),
    };
    handler = new KeyboardFocusHandler(view);
  });

  hooks.afterEach(function () {
    handler.cleanup();
    sinon.restore();
  });

  test("treats hidden inputs as text inputs and excludes checkboxes", function (assert) {
    const hiddenInput = document.createElement("input");
    hiddenInput.type = "hidden";

    const checkbox = document.createElement("input");
    checkbox.type = "checkbox";

    assert.true(
      isTextInput(hiddenInput),
      "hidden inputs use the text-input path"
    );
    assert.false(isTextInput(checkbox), "non-text controls are excluded");
  });

  test("moving focus between inputs replaces the viewport listener", function (assert) {
    const viewport = window.visualViewport;
    const addListener = sinon.spy(viewport, "addEventListener");
    const removeListener = sinon.spy(viewport, "removeEventListener");

    handler.handleFocus({ target: document.createElement("input") }, true);
    handler.handleFocus({ target: document.createElement("input") }, true);

    const resizes = addListener.withArgs("resize");
    assert.true(resizes.calledTwice, "each input registers a resize listener");
    assert.true(
      removeListener.calledOnceWith("resize", resizes.firstCall.args[1]),
      "switching inputs removes the first listener"
    );

    handler.cleanup();
    assert.true(
      removeListener.calledWith("resize", resizes.secondCall.args[1]),
      "cleanup removes the second listener"
    );
  });

  test.each(
    "a small viewport resize keeps the original keyboard deadline",
    {
      "before the deadline": { elapsed: 500, expected: 1 },
      "after the deadline": { elapsed: 901, expected: 0 },
    },
    function (assert, { elapsed, expected }) {
      const clock = sinon.useFakeTimers();
      const viewport = window.visualViewport;
      let height = window.innerHeight - 20;
      sinon.stub(viewport, "height").get(() => height);
      const { safeAreaHandler } = view;
      safeAreaHandler.getVisualViewportBounds = () => ({
        top: 0,
        bottom: height,
      });
      safeAreaHandler.update = sinon.spy();

      const input = document.createElement("input");
      sinon
        .stub(input, "getBoundingClientRect")
        .returns({ top: 70, bottom: 95 });
      view.viewElement.scrollBy = sinon.spy();
      Object.defineProperty(view.viewElement, "scrollHeight", { value: 500 });
      handler.handleFocus({ target: input }, true);
      viewport.dispatchEvent(new Event("resize"));
      clock.tick(elapsed);

      height = window.innerHeight - 300;
      viewport.dispatchEvent(new Event("resize"));
      assert.strictEqual(
        safeAreaHandler.update.callCount,
        expected,
        "safe area updates"
      );
      assert.strictEqual(
        view.viewElement.scrollBy.callCount,
        expected,
        "focus scrolls"
      );
    }
  );

  test("focusing a text input does not mark a scroll before one occurs", function (assert) {
    handler.handleFocus({ target: document.createElement("input") }, true);

    assert.false(
      handler.scrollTriggeredByFocus,
      "focus alone does not suppress the next user scroll"
    );
  });

  test("blur preserves a safe-area scroll marker until scroll end", function (assert) {
    view.safeAreaHandler.update = () => {
      handler.scrollTriggeredByFocus = true;
    };
    handler.handleBlur({
      target: document.createElement("input"),
      relatedTarget: null,
    });

    assert.true(
      handler.scrollTriggeredByFocus,
      "the marker survives until View handles scroll end"
    );
  });
});
