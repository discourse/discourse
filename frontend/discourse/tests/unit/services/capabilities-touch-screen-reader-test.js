import { module, test } from "qunit";
import sinon from "sinon";
import {
  capabilities,
  resetInteractionModality,
} from "discourse/services/capabilities";

function click(init) {
  document.body.dispatchEvent(
    new PointerEvent("click", { bubbles: true, cancelable: true, ...init })
  );
}

function press() {
  document.body.dispatchEvent(
    new PointerEvent("pointerdown", { bubbles: true, pointerType: "touch" })
  );
}

function focusWithoutPress() {
  const input = document.createElement("input");
  document.querySelector("#ember-testing").append(input);
  input.focus();
  input.remove();
}

module("Unit | Service | capabilities | touch screen reader", function () {
  test("every test starts with no screen reader assumed", function (assert) {
    sinon.stub(capabilities, "isIOS").value(true);
    assert.false(capabilities.isTouchScreenReader);
  });

  test("a click with no pointer marks a screen reader on iOS until the next press", function (assert) {
    sinon.stub(capabilities, "isIOS").value(true);

    click({ detail: 0 });
    assert.true(capabilities.isTouchScreenReader, "a virtual click");

    press();
    assert.false(capabilities.isTouchScreenReader, "a real press clears it");
  });

  test("TalkBack's click carries a touch pointer and a pressed button", function (assert) {
    const talkBack = { detail: 1, buttons: 1, pointerType: "touch" };

    sinon.stub(capabilities, "isAndroid").value(true);
    click(talkBack);
    assert.true(capabilities.isTouchScreenReader, "on Android");

    resetInteractionModality();
    sinon.restore();
    sinon.stub(capabilities, "isIOS").value(true);
    click(talkBack);
    assert.false(
      capabilities.isTouchScreenReader,
      "the same click on iOS is a finger"
    );
  });

  test("focus with no press before it marks a screen reader", function (assert) {
    sinon.stub(capabilities, "isIOS").value(true);

    press();
    focusWithoutPress();
    assert.false(capabilities.isTouchScreenReader, "focus after a press");

    focusWithoutPress();
    assert.true(capabilities.isTouchScreenReader, "focus with no press");
  });

  test("focus the window restores is not a screen reader", function (assert) {
    sinon.stub(capabilities, "isIOS").value(true);

    window.dispatchEvent(new Event("blur"));
    focusWithoutPress();
    assert.false(capabilities.isTouchScreenReader);
  });

  test("a desktop screen reader is not a touch screen reader", function (assert) {
    sinon.stub(capabilities, "isIOS").value(false);
    sinon.stub(capabilities, "isAndroid").value(false);

    click({ detail: 0 });
    assert.false(capabilities.isTouchScreenReader);
  });
});
