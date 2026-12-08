import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { waitForAnimationEnd } from "discourse/lib/animation-utils";

module("Unit | Lib | animation-utils", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.element = document.createElement("div");
    document.querySelector("#ember-testing").appendChild(this.element);
  });

  hooks.afterEach(function () {
    this.element.remove();
  });

  test("waitForAnimationEnd resolves when the animation ends", async function (assert) {
    this.element.style.animation = "none 9s";

    const started = performance.now();
    const waiting = waitForAnimationEnd(this.element);
    this.element.dispatchEvent(new Event("animationend"));
    await waiting;

    assert.true(
      performance.now() - started < 1000,
      "it does not wait for the animation's length"
    );
  });

  test("waitForAnimationEnd gives up after the animation's length when no end is reported", async function (assert) {
    this.element.style.animation = "none 0.2s 0.1s";
    let resolved = false;

    const started = performance.now();
    waitForAnimationEnd(this.element).then(() => (resolved = true));
    await settled();

    assert.true(resolved, "settled() waits for it");
    assert.true(
      performance.now() - started >= 340,
      "it waits for the duration and the delay, plus a margin"
    );
  });
});
