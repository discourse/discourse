import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import FocusManagement from "discourse/float-kit/components/d-sheet/focus-management";

module("Unit | Lib | float-kit | focus-management", function (hooks) {
  setupTest(hooks);

  test.each(
    "autofocus skips unavailable controls",
    ["disabled fieldset", "hidden fieldset"],
    function (assert, state) {
      const view = document.createElement("div");
      const group = document.createElement("fieldset");
      if (state === "disabled fieldset") {
        group.disabled = true;
      } else {
        group.style.visibility = "hidden";
      }
      group.append(document.createElement("input"));
      const button = document.createElement("button");
      view.append(group, button);
      document.querySelector("#qunit-fixture").append(view);

      new FocusManagement({ view }).executeAutoFocusOnPresent();

      assert.strictEqual(document.activeElement, button);
    }
  );

  test.each(
    "autofocus continues past a candidate unable to take focus",
    {
      "static text": ["contenteditable", "false"],
      "invalid tab index": ["tabindex", "invalid"],
    },
    function (assert, [attribute, value]) {
      const view = document.createElement("div");
      const unavailable = document.createElement("div");
      unavailable.setAttribute(attribute, value);
      unavailable.textContent = "Unavailable";
      const button = document.createElement("button");
      view.append(unavailable, button);
      document.querySelector("#qunit-fixture").append(view);

      new FocusManagement({ view }).executeAutoFocusOnPresent();

      assert.dom(button).isFocused();
    }
  );

  test("autofocus respects a control that redirects focus", function (assert) {
    const view = document.createElement("div");
    const first = document.createElement("button");
    const second = document.createElement("button");
    const redirected = document.createElement("button");
    first.addEventListener("focus", () => redirected.focus());
    view.append(first, second, redirected);
    document.querySelector("#qunit-fixture").append(view);

    new FocusManagement({ view }).executeAutoFocusOnPresent();

    assert.dom(redirected).isFocused();
  });

  test("a null focus option preserves focus when the sheet opens", function (assert) {
    const outside = document.createElement("button");
    const view = document.createElement("div");
    const inside = document.createElement("button");
    const controller = {
      id: "focus-sheet",
      onPresentAutoFocus: { focus: null },
      sheetRegistry: null,
      view,
    };

    view.tabIndex = -1;
    view.append(inside);
    document.querySelector("#qunit-fixture").append(outside, view);
    outside.focus();

    new FocusManagement(controller).executeAutoFocusOnPresent();

    assert.strictEqual(
      document.activeElement,
      outside,
      "an explicit null focus behavior leaves current focus unchanged"
    );
  });
});
