import {
  click,
  find,
  findAll,
  focus,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DToast from "discourse/float-kit/components/d-toast";
import DToasts from "discourse/float-kit/components/d-toasts";
import DToastInstance from "discourse/float-kit/lib/d-toast-instance";
import { withSilencedDeprecations } from "discourse/lib/deprecated";
import { forceMobile } from "discourse/lib/mobile";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  skipSheetAnimations,
  useSheetUnmountClock,
  waitForSheetOpen,
} from "discourse/tests/helpers/d-sheet-helper";
import DStack from "discourse/ui-kit/d-stack";

const FRONT_TOAST = ".d-toast__inner-content[data-front='true']";
const PROGRESS_BAR = ".fk-d-default-toast__progress-bar";

function useToastClock() {
  const clock = sinon.useFakeTimers({
    toFake: ["setTimeout", "clearTimeout", "performance"],
    shouldAdvanceTime: true,
  });

  return async (ms = 15000) => {
    clock.tick(ms);
    await settled();
  };
}

module("Integration | Component | FloatKit | DToast", function (hooks) {
  setupRenderingTest(hooks);

  test("Android toasts open from the top", async function (assert) {
    sinon.stub(capabilities, "isAndroid").value(true);
    const toasts = this.owner.lookup("service:toasts");
    toasts.show({ autoClose: false, data: { message: "Saved" } });

    await render(<template><DToasts /></template>);
    await waitFor(".d-toast");

    assert
      .dom(".d-toast[data-d-sheet~='top']")
      .includesText("Saved", "the toast renders on the top track");
  });

  test("a toast leaves the site header accessible", async function (assert) {
    const toasts = this.owner.lookup("service:toasts");
    toasts.success({ autoClose: false, data: { message: "Approved" } });

    await render(
      <template>
        <div style="--header-offset: 64px;">
          <header
            style="position: fixed; inset: 0 0 auto; height: var(--header-offset);"
          ></header>
          <DToasts />
        </div>
      </template>
    );
    await waitForSheetOpen();

    const siteHeader = find("header");
    const { left, width, top } = find(
      ".fk-d-default-toast"
    ).getBoundingClientRect();
    const bounds = siteHeader.getBoundingClientRect();
    assert.true(top >= bounds.bottom, "the toast opens below the header");
    assert.strictEqual(
      document.elementFromPoint(
        left + width / 2,
        bounds.top + bounds.height / 2
      ),
      siteHeader,
      "the header still receives clicks"
    );
  });

  test("only the visible toast intercepts taps", async function (assert) {
    const toasts = this.owner.lookup("service:toasts");
    toasts.show({ autoClose: false, data: { message: "Saved" } });

    await render(
      <template>
        <button
          class="under-toast"
          style="position: fixed; inset: 0;"
          type="button"
        >Page action</button>
        <DToasts />
      </template>
    );
    await waitForSheetOpen();

    const toast = find(".fk-d-default-toast");
    const pageAction = find(".under-toast");
    const { left, width, top, bottom } = toast.getBoundingClientRect();
    const hit = (y) => document.elementFromPoint(left + width / 2, y);

    assert.strictEqual(
      hit(top - 3),
      pageAction,
      "the top padding lets taps through"
    );
    assert.true(
      toast.contains(hit((top + bottom) / 2)),
      "the toast remains interactive"
    );
    assert.strictEqual(
      hit(bottom + 3),
      pageAction,
      "the unused sheet height lets taps through"
    );
  });

  test("an incoming toast leaves focus in the current input", async function (assert) {
    const advance = useToastClock();
    skipSheetAnimations();
    const toasts = this.owner.lookup("service:toasts");
    await render(
      <template>
        <input type="text" />
        <DToasts />
      </template>
    );
    await focus("input");

    toasts.success({ data: { message: "Saved" }, duration: "extra-long" });
    await waitForSheetOpen();
    assert
      .dom("input")
      .isFocused("typing can continue while the toast is visible");

    await advance();
    await waitFor(".d-toast[data-d-sheet~='closed']");
    await advance(3000);
    assert.dom(".d-toast").doesNotExist();
    assert.dom("input").isFocused("auto-close leaves the input focused");
  });

  test("a toast expires even when CSS animations are disabled", async function (assert) {
    skipSheetAnimations();
    const advance = useToastClock();
    this.owner.lookup("service:toasts").success({
      data: { message: "Saved" },
      showProgressBar: true,
    });

    await render(<template><DToasts /></template>);
    await waitForSheetOpen();
    find(PROGRESS_BAR).style.setProperty("animation", "none", "important");
    await advance(3000);
    assert.dom(FRONT_TOAST).doesNotExist();
  });

  test("a custom body can auto-close without rendering a progress bar", async function (assert) {
    const advance = useToastClock();
    skipSheetAnimations();
    const Body = <template>
      <div ...attributes>{{@data.message}}</div>
    </template>;
    const toasts = this.owner.lookup("service:toasts");
    toasts.show({
      component: Body,
      data: { message: "Saved" },
      duration: "extra-long",
      showProgressBar: true,
    });

    await render(<template><DToasts /></template>);
    await waitForSheetOpen();
    assert.dom(".d-toast").includesText("Saved", "the custom body is visible");
    assert.dom(PROGRESS_BAR).doesNotExist();

    await advance();
    assert
      .dom(".d-toast__inner-content")
      .hasAttribute(
        "data-presented",
        "false",
        "the timer dismisses the custom body"
      );
  });

  test("a paused progress bar cannot dismiss a toast", async function (assert) {
    const advance = useToastClock();
    skipSheetAnimations();
    const toasts = this.owner.lookup("service:toasts");
    toasts.success({
      data: { message: "Saved" },
      duration: "extra-long",
      showProgressBar: true,
    });
    await render(<template><DToasts /></template>);
    await waitForSheetOpen();
    assert.dom(PROGRESS_BAR).exists({ count: 1 });

    const content = ".d-toast__inner-content";

    await advance(5000);
    await triggerEvent(content, "pointerenter", { pointerType: "mouse" });
    await triggerEvent(content, "pointerdown", { pointerType: "touch" });
    await triggerEvent(content, "pointerup", { pointerType: "touch" });
    assert
      .dom(PROGRESS_BAR)
      .hasStyle(
        { animationPlayState: "paused" },
        "the mouse still hovers over the toast after a tap"
      );
    await advance();
    assert
      .dom(content)
      .hasAttribute("data-presented", "true", "the paused toast remains open");

    await triggerEvent(content, "pointerleave", { pointerType: "mouse" });
    assert.dom(PROGRESS_BAR).hasStyle({ animationPlayState: "running" });

    await triggerEvent(content, "pointerdown", { pointerType: "touch" });
    assert.dom(PROGRESS_BAR).hasStyle({ animationPlayState: "paused" });
    await advance();
    assert
      .dom(content)
      .hasAttribute("data-presented", "true", "holding the toast pauses it");

    const secondTouch = { pointerType: "touch", pointerId: 2 };
    await triggerEvent(content, "pointerdown", secondTouch);
    await triggerEvent(content, "pointercancel", { pointerType: "touch" });
    assert
      .dom(PROGRESS_BAR)
      .hasStyle(
        { animationPlayState: "paused" },
        "the second touch still holds the toast"
      );

    await triggerEvent(content, "pointerup", secondTouch);
    assert.dom(PROGRESS_BAR).hasStyle({ animationPlayState: "running" });
    await advance(9000);
    assert.dom(content).hasAttribute("data-presented", "true");
    await advance(1000);
    assert
      .dom(content)
      .hasAttribute(
        "data-presented",
        "false",
        "the running timer dismisses the toast"
      );
  });

  test("closing the front toast brings an older notification back into view", async function (assert) {
    skipSheetAnimations();
    function stackOrder() {
      return findAll(".d-toast")
        .sort((a, b) => getComputedStyle(a).zIndex - getComputedStyle(b).zIndex)
        .map((element) =>
          element
            .querySelector(".fk-d-default-toast__description")
            .textContent.trim()
        );
    }

    const toasts = this.owner.lookup("service:toasts");
    toasts.show({
      autoClose: false,
      class: "oldest",
      data: { message: "First" },
    });
    for (const message of ["Second", "Third", "Fourth"]) {
      toasts.show({ autoClose: false, data: { message } });
    }

    await render(<template><DToasts /></template>);
    await waitForSheetOpen({ count: 3 });
    assert.deepEqual(
      stackOrder(),
      ["Second", "Third", "Fourth"],
      "only the newest three are visible in order"
    );
    assert
      .dom(FRONT_TOAST)
      .includesText("Fourth", "the newest notification is in front");

    const finishUnmount = useSheetUnmountClock();
    await click(`${FRONT_TOAST} .fk-d-default-toast__close-btn`);
    await finishUnmount();
    await waitFor(".oldest[data-d-sheet~='staging-none']", { timeout: 5000 });
    assert.deepEqual(
      stackOrder(),
      ["First", "Second", "Third"],
      "the oldest notification returns behind the other two"
    );
    assert
      .dom(FRONT_TOAST)
      .includesText(
        "Third",
        "the next most recent notification takes the front"
      );

    await triggerKeyEvent(document, "keydown", "Escape");
    assert
      .dom(FRONT_TOAST)
      .includesText(
        "Second",
        "Escape dismisses the visible front notification"
      );
    assert
      .dom(".oldest .d-toast__inner-content")
      .hasAttribute("data-presented", "true", "the oldest stays open");
  });

  test("a covered toast action can only receive focus once it reaches the front", async function (assert) {
    skipSheetAnimations();
    const toasts = this.owner.lookup("service:toasts");
    toasts.show({
      autoClose: false,
      data: { message: "Saved", action: { label: "Undo" } },
    });
    toasts.show({ autoClose: false, data: { message: "Updated" } });

    await render(<template><DToasts /></template>);
    await waitForSheetOpen({ count: 2 });
    const undo = find(".fk-d-default-toast__action-btn");
    const view = undo.closest(".d-toast");
    assert.dom(view).hasAttribute("inert");
    undo.focus();
    assert.dom(undo).isNotFocused("the newer toast covers Undo");

    await click(`${FRONT_TOAST} .fk-d-default-toast__close-btn`);
    assert.dom(view).doesNotHaveAttribute("inert");
    undo.focus();
    assert.dom(undo).isFocused("Undo is available on the front toast");
  });

  for (const { order, beforeSheets } of [
    { order: "before", beforeSheets: true },
    { order: "after", beforeSheets: false },
  ]) {
    test(`pressing a button on a toast shown ${order} nested sheets keeps them open`, async function (assert) {
      skipSheetAnimations();
      const toasts = this.owner.lookup("service:toasts");
      const showToasts = () => {
        for (const message of ["Saved", "Updated"]) {
          toasts.show({
            autoClose: false,
            data: {
              message,
              cancel: { onClick: () => assert.step(message) },
            },
          });
        }
      };
      if (beforeSheets) {
        showToasts();
      }

      await render(
        <template>
          <DStack as |stack|>
            <stack.Trigger class="open-parent">Open</stack.Trigger>
            <stack.Content as |content|>
              <content.Title>Parent</content.Title>
              <content.Stack as |nested|>
                <nested.Trigger class="open-nested">Open nested</nested.Trigger>
                <nested.Content as |nestedContent|>
                  <nestedContent.Title>Nested</nestedContent.Title>
                </nested.Content>
              </content.Stack>
            </stack.Content>
          </DStack>
          <DToasts />
        </template>
      );
      await click(".open-parent");
      await waitForSheetOpen({ count: beforeSheets ? 3 : 1 });
      await click(".open-nested");
      await waitForSheetOpen({ count: beforeSheets ? 4 : 2 });
      if (!beforeSheets) {
        showToasts();
        await waitForSheetOpen({ count: 4 });
      }

      for (const message of ["Updated", "Saved"]) {
        const cancel = `${FRONT_TOAST} .fk-d-default-toast__cancel-btn`;
        await focus(cancel);
        assert.dom(cancel).isFocused("the toast button accepts focus");

        await click(cancel);
        assert.verifySteps([message], "the button runs its action");
        assert
          .dom(".d-stack__view:not([data-d-sheet~='closed'])")
          .exists({ count: 2 }, "both sheets stay open");
      }
    });
  }

  test("a burst of notifications releases a displaced closing toast", async function (assert) {
    const reducedMotion = skipSheetAnimations();
    const toasts = this.owner.lookup("service:toasts");
    const show = (message) =>
      toasts.show({ autoClose: false, data: { message } });
    const previous = show("Previous");
    const outgoing = show("Exiting");
    await render(<template><DToasts /></template>);
    await waitForSheetOpen({ count: 2 });
    reducedMotion.matches = false;
    await click(`${FRONT_TOAST} .fk-d-default-toast__close-btn`);
    assert.true(outgoing.dismissed);
    const closing = find(".d-toast[data-d-sheet~='staging-closing']");
    assert
      .dom(closing)
      .includesText("Exiting", "the burst interrupts a closing toast");
    const wrapper = closing.querySelector("[data-d-sheet~='content-wrapper']");
    await waitUntil(
      () =>
        wrapper
          .getAnimations()
          .some((animation) => animation.playState === "running"),
      {
        timeoutMessage:
          "the outgoing toast starts animating before displacement",
      }
    );

    reducedMotion.matches = true;
    const incoming = ["A", "B", "C"].map(show);
    assert.false(
      toasts.activeToasts.includes(outgoing),
      "displacement releases the closing toast immediately"
    );
    await waitForSheetOpen({ count: 3 });
    assert.dom(".d-toast").exists({ count: 3 });
    for (const toast of incoming) {
      toast.close();
    }
    await waitForSheetOpen();

    assert.strictEqual(toasts.activeToasts.length, 1);
    assert.strictEqual(toasts.activeToasts[0], previous);
    assert.dom(FRONT_TOAST).includesText("Previous");
  });

  test("auto-close promotes the previous toast as soon as dismissal starts", async function (assert) {
    const advance = useToastClock();
    const toasts = this.owner.lookup("service:toasts");
    toasts.show({ autoClose: false, data: { message: "First" } });
    toasts.show({ duration: "extra-long", data: { message: "Second" } });
    await render(<template><DToasts /></template>);
    await waitForSheetOpen({ count: 2 });

    assert.dom(PROGRESS_BAR).doesNotExist();
    assert
      .dom(FRONT_TOAST)
      .includesText("Second", "the newest toast starts in front");
    const first = find(
      ".d-toast__inner-content[data-front='false'] .fk-d-default-toast"
    );
    const second = find(`${FRONT_TOAST} .fk-d-default-toast`);
    assert.strictEqual(
      first.style.maxHeight,
      `${second.offsetHeight}px`,
      "the front toast limits the height of the one behind it"
    );
    await advance();

    assert
      .dom(".d-toast")
      .exists({ count: 2 }, "the outgoing toast is still mounted");
    assert
      .dom(FRONT_TOAST)
      .includesText("First", "the earlier toast is interactive again");
    assert.strictEqual(
      first.style.maxHeight,
      "",
      "the front toast can grow to its full height"
    );
  });

  test("touch movement without native scrolling does not close", async function (assert) {
    forceMobile();
    const toasts = this.owner.lookup("service:toasts");
    const toast = toasts.show({ autoClose: false });

    await render(
      <template>
        <section class="fk-d-toasts"><DToast @toast={{toast}} /></section>
      </template>
    );
    await waitFor(".d-toast");

    assert
      .dom(".d-toast")
      .doesNotHaveAttribute("role", "the toast preset has no sheet role");

    await triggerEvent(".d-toast", "touchstart", {
      touches: [{ clientX: 0, clientY: 0 }],
      changedTouches: [{ clientX: 0, clientY: 0 }],
    });

    await triggerEvent(".d-toast", "touchmove", {
      touches: [{ clientX: 0, clientY: -100 }],
      changedTouches: [{ clientX: 0, clientY: -100 }],
    });

    await triggerEvent(".d-toast", "touchend", {
      touches: [{ clientX: 0, clientY: -100 }],
      changedTouches: [{ clientX: 0, clientY: -100 }],
    });

    assert.false(toast.dismissed, "a touch alone does not start dismissal");
    assert.true(
      toasts.activeToasts.includes(toast),
      "native scrolling owns swipe dismissal"
    );
  });

  test("duration", function (assert) {
    const durationMs = (duration) =>
      new DToastInstance(this.owner, { duration }).duration;

    withSilencedDeprecations("float-kit.d-toast.duration", () => {
      assert.strictEqual(
        durationMs(9999),
        9999,
        "it accepts an arbitrary duration for backwards compatibility"
      );
    });

    assert.strictEqual(durationMs("short"), 3000, "short lasts 3 seconds");
    assert.strictEqual(durationMs("long"), 5000, "long lasts 5 seconds");
    assert.strictEqual(
      durationMs("extra-long"),
      15000,
      "extra-long lasts 15 seconds"
    );
  });
});
