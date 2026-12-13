import { tracked } from "@glimmer/tracking";
import { clearRender, find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import nativeFocusScrollPrevention from "discourse/float-kit/components/d-scroll/native-focus-scroll-prevention";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const CLONE_SELECTOR = "[data-d-scroll-clone='true']";

function blurNearViewportBottom(source, relatedTarget) {
  source.getBoundingClientRect = () => ({
    bottom: window.visualViewport?.height ?? 0,
    height: 40,
  });
  source.dispatchEvent(new FocusEvent("blur", { relatedTarget }));
}

module(
  "Integration | Component | FloatKit | native focus scroll prevention",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      sinon.stub(capabilities, "isWebKit").value(true);
      sinon.stub(capabilities, "isAppleMobile").value(true);
      this.blurListeners = sinon
        .spy(document, "addEventListener")
        .withArgs("blur", sinon.match.func, { capture: true, passive: false });
      this.removeDocumentListener = sinon.spy(document, "removeEventListener");
    });

    hooks.afterEach(async function () {
      await clearRender();
      this.clock?.restore();
      sinon.restore();
    });

    test("destroying one preventer cancels only its pending focus job", async function (assert) {
      const showFirst = tracked(true);

      await render(
        <template>
          {{#if showFirst.value}}
            <div
              class="first-container"
              data-d-scroll="scroll-container"
              {{nativeFocusScrollPrevention true}}
            >
              <input class="first-source" />
              <textarea class="first-target"></textarea>
            </div>
          {{/if}}
          <div
            class="second-container"
            data-d-scroll="scroll-container"
            {{nativeFocusScrollPrevention true}}
          >
            <input class="second-source" />
            <textarea class="second-target"></textarea>
          </div>
        </template>
      );

      this.clock = sinon.useFakeTimers({
        toFake: ["setTimeout", "clearTimeout"],
      });
      const firstTarget = find(".first-target");
      const focusFirstTarget = sinon.spy(firstTarget, "focus");

      assert
        .dom(".first-container")
        .hasAttribute("data-d-scroll-focus-prevention", "true");
      const blurListener = this.blurListeners.lastCall.args[1];
      blurNearViewportBottom(find(".first-source"), firstTarget);
      assert.notStrictEqual(
        document.querySelector(CLONE_SELECTOR),
        null,
        "a clone is pending"
      );

      showFirst.value = false;
      await settled();

      assert.strictEqual(
        document.querySelector(CLONE_SELECTOR),
        null,
        "destroying the owner removes its clone immediately"
      );

      this.clock.tick(32);
      assert.false(
        focusFirstTarget.called,
        "the destroyed owner's target is not refocused"
      );
      assert.false(
        this.removeDocumentListener.calledWith("blur", blurListener),
        "the remaining preventer retains the global blur listener"
      );

      const secondTarget = find(".second-target");
      const focusSecondTarget = sinon.spy(secondTarget, "focus");
      blurNearViewportBottom(find(".second-source"), secondTarget);

      assert.notStrictEqual(
        document.querySelector(CLONE_SELECTOR),
        null,
        "the remaining preventer retains the global listeners"
      );

      this.clock.tick(32);
      assert.true(
        focusSecondTarget.calledOnce,
        "the remaining preventer's focus job still completes"
      );
    });

    test("disabling prevention cancels its pending focus job", async function (assert) {
      const enabled = tracked(true);

      await render(
        <template>
          <div
            class="focus-container"
            data-d-scroll="scroll-container"
            {{nativeFocusScrollPrevention enabled.value}}
          >
            <input class="source" />
            <textarea class="target"></textarea>
          </div>
        </template>
      );

      this.clock = sinon.useFakeTimers({
        toFake: ["setTimeout", "clearTimeout"],
      });
      const target = find(".target");
      const focusTarget = sinon.spy(target, "focus");

      assert
        .dom(".focus-container")
        .hasAttribute("data-d-scroll-focus-prevention", "true");
      const blurListener = this.blurListeners.lastCall.args[1];
      blurNearViewportBottom(find(".source"), target);
      assert.notStrictEqual(
        document.querySelector(CLONE_SELECTOR),
        null,
        "a clone is pending"
      );

      enabled.value = false;
      await settled();

      assert.strictEqual(
        document.querySelector(CLONE_SELECTOR),
        null,
        "disabling prevention removes its clone immediately"
      );

      this.clock.tick(32);
      assert.false(
        focusTarget.called,
        "disabled prevention cannot reclaim focus"
      );
      assert.true(
        this.removeDocumentListener.calledWith("blur", blurListener),
        "the last preventer unregisters the global blur listener"
      );

      enabled.value = true;
      await settled();
      const nextListener = this.blurListeners.lastCall.args[1];
      assert.notStrictEqual(
        nextListener,
        blurListener,
        "reenabling registers a new listener"
      );
      await clearRender();
      assert.true(
        this.removeDocumentListener.calledWith("blur", nextListener),
        "teardown after reenabling releases the new listener"
      );
    });

    test("a pending target must remain in the same enabled owner", async function (assert) {
      await render(
        <template>
          <div
            class="first-container"
            data-d-scroll="scroll-container"
            {{nativeFocusScrollPrevention true}}
          >
            <input class="source" />
            <textarea class="target"></textarea>
          </div>
          <div
            class="second-container"
            data-d-scroll="scroll-container"
            {{nativeFocusScrollPrevention true}}
          ></div>
        </template>
      );

      this.clock = sinon.useFakeTimers({
        toFake: ["setTimeout", "clearTimeout"],
      });
      const target = find(".target");
      const focusTarget = sinon.spy(target, "focus");

      assert
        .dom(".first-container")
        .hasAttribute("data-d-scroll-focus-prevention", "true");
      blurNearViewportBottom(find(".source"), target);
      find(".second-container").append(target);
      this.clock.tick(32);

      assert.false(
        focusTarget.called,
        "a connected target moved to another preventer is not refocused"
      );
      assert.strictEqual(
        document.querySelector(CLONE_SELECTOR),
        null,
        "the stale clone is still removed"
      );
    });

    test("a newer focus job replaces the pending job for its owner", async function (assert) {
      await render(
        <template>
          <div
            data-d-scroll="scroll-container"
            {{nativeFocusScrollPrevention true}}
          >
            <input class="first-source" />
            <textarea class="first-target"></textarea>
            <input class="second-source" />
            <textarea class="second-target"></textarea>
          </div>
        </template>
      );

      this.clock = sinon.useFakeTimers({
        toFake: ["setTimeout", "clearTimeout"],
      });
      const firstTarget = find(".first-target");
      const secondTarget = find(".second-target");
      const focusFirstTarget = sinon.spy(firstTarget, "focus");
      const focusSecondTarget = sinon.spy(secondTarget, "focus");

      assert
        .dom("[data-d-scroll~='scroll-container']")
        .hasAttribute("data-d-scroll-focus-prevention", "true");
      blurNearViewportBottom(find(".first-source"), firstTarget);
      const firstClone = document.querySelector(CLONE_SELECTOR);
      blurNearViewportBottom(find(".second-source"), secondTarget);

      assert.false(firstClone.isConnected, "the superseded clone is removed");
      assert.strictEqual(
        document.querySelectorAll(CLONE_SELECTOR).length,
        1,
        "only the newest clone remains"
      );

      this.clock.tick(32);

      assert.false(
        focusFirstTarget.called,
        "the superseded target is not refocused"
      );
      assert.true(
        focusSecondTarget.calledOnce,
        "the newest target receives focus"
      );
    });
  }
);
