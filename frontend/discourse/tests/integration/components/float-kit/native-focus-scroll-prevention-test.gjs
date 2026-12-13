import { tracked } from "@glimmer/tracking";
import { clearRender, find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import nativeFocusScrollPrevention from "discourse/float-kit/components/d-scroll/native-focus-scroll-prevention";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const CLONE_SELECTOR = "[data-d-scroll-clone='true']";

const FocusContainer = <template>
  <div
    data-d-scroll="scroll-container"
    ...attributes
    {{nativeFocusScrollPrevention @enabled}}
  >
    {{yield}}
  </div>
</template>;

function blurNearViewportBottom(sourceSelector, targetSelector) {
  const source = find(sourceSelector);
  const relatedTarget = find(targetSelector);
  const focus = sinon.spy(relatedTarget, "focus");
  source.getBoundingClientRect = () => ({
    bottom: window.visualViewport?.height ?? 0,
    height: 40,
  });
  source.dispatchEvent(new FocusEvent("blur", { relatedTarget }));
  return focus;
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
      this.clock = sinon.useFakeTimers({
        toFake: ["setTimeout", "clearTimeout"],
      });
    });

    hooks.afterEach(async function () {
      await clearRender();
      sinon.restore();
    });

    test("only the first focus inside an enabled view moves the caret to the end", async function (assert) {
      await render(
        <template>
          <input class="outside" value="outside" />
          <FocusContainer @enabled={{true}}>
            <input class="inside" value="inside" />
            <FocusContainer @enabled={{false}}>
              <textarea class="nested">nested</textarea>
            </FocusContainer>
          </FocusContainer>
        </template>
      );

      function focusAtStart(selector) {
        const input = find(selector);
        input.setSelectionRange(0, 0);
        input.focus();
        return input.selectionStart;
      }

      assert.strictEqual(focusAtStart(".outside"), 0, "outside the view");
      assert.strictEqual(focusAtStart(".inside"), 6, "first focus");
      assert.strictEqual(focusAtStart(".nested"), 0, "disabled nested view");
      assert.strictEqual(focusAtStart(".inside"), 0, "returning to the input");
    });

    test("destroying one preventer cancels only its pending focus job", async function (assert) {
      const showFirst = tracked(true);

      await render(
        <template>
          {{#if showFirst.value}}
            <FocusContainer class="first-container" @enabled={{true}}>
              <input class="first-source" />
              <textarea class="first-target"></textarea>
            </FocusContainer>
          {{/if}}
          <FocusContainer class="second-container" @enabled={{true}}>
            <input class="second-source" />
            <textarea class="second-target"></textarea>
          </FocusContainer>
        </template>
      );

      const blurListener = this.blurListeners.lastCall.args[1];
      const focusFirstTarget = blurNearViewportBottom(
        ".first-source",
        ".first-target"
      );
      assert
        .dom(CLONE_SELECTOR, document.documentElement)
        .exists("a clone is pending");

      showFirst.value = false;
      await settled();

      assert
        .dom(CLONE_SELECTOR, document.documentElement)
        .doesNotExist("destroying the owner removes its clone immediately");

      this.clock.tick(32);
      assert.false(
        focusFirstTarget.called,
        "the destroyed owner's target is not refocused"
      );
      assert.false(
        this.removeDocumentListener.calledWith("blur", blurListener),
        "the remaining preventer retains the global blur listener"
      );

      const focusSecondTarget = blurNearViewportBottom(
        ".second-source",
        ".second-target"
      );

      assert
        .dom(CLONE_SELECTOR, document.documentElement)
        .exists("the remaining preventer retains the global listeners");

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
          <FocusContainer class="focus-container" @enabled={{enabled.value}}>
            <input class="source" />
            <textarea class="target"></textarea>
          </FocusContainer>
        </template>
      );

      const blurListener = this.blurListeners.lastCall.args[1];
      const focusTarget = blurNearViewportBottom(".source", ".target");
      assert
        .dom(CLONE_SELECTOR, document.documentElement)
        .exists("a clone is pending");

      assert
        .dom(".focus-container")
        .hasAttribute(
          "data-d-scroll-focus-prevention",
          "true",
          "focus prevention is active"
        );
      enabled.value = false;
      await settled();

      assert
        .dom(CLONE_SELECTOR, document.documentElement)
        .doesNotExist("disabling prevention removes its clone immediately");

      this.clock.tick(32);
      assert.false(
        focusTarget.called,
        "disabled prevention cannot reclaim focus"
      );
      assert.true(
        this.removeDocumentListener.calledWith("blur", blurListener),
        "the last preventer unregisters the global blur listener"
      );

      assert
        .dom(".focus-container")
        .doesNotHaveAttribute(
          "data-d-scroll-focus-prevention",
          "the disabled container releases its marker"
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
          <FocusContainer class="first-container" @enabled={{true}}>
            <input class="source" />
            <textarea class="target"></textarea>
          </FocusContainer>
          <FocusContainer class="second-container" @enabled={{true}} />
        </template>
      );

      const focusTarget = blurNearViewportBottom(".source", ".target");
      find(".second-container").append(find(".target"));
      this.clock.tick(32);

      assert.false(
        focusTarget.called,
        "a connected target moved to another preventer is not refocused"
      );
      assert
        .dom(CLONE_SELECTOR, document.documentElement)
        .doesNotExist("the stale clone is still removed");
    });

    test("a newer focus job replaces the pending job for its owner", async function (assert) {
      await render(
        <template>
          <FocusContainer @enabled={{true}}>
            <input class="first-source" />
            <textarea class="first-target"></textarea>
            <input class="second-source" />
            <textarea class="second-target"></textarea>
          </FocusContainer>
        </template>
      );

      const focusFirstTarget = blurNearViewportBottom(
        ".first-source",
        ".first-target"
      );
      const firstClone = document.querySelector(CLONE_SELECTOR);
      const focusSecondTarget = blurNearViewportBottom(
        ".second-source",
        ".second-target"
      );

      assert.false(firstClone.isConnected, "the superseded clone is removed");
      assert
        .dom(CLONE_SELECTOR, document.documentElement)
        .exists({ count: 1 }, "only the newest clone remains");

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
