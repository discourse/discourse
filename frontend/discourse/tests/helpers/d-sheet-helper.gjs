import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  getRootElement,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import sinon from "sinon";
import { capabilities } from "discourse/services/capabilities";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";

const VIEW = "[data-d-sheet~='view']";
const OPEN_VIEW = `${VIEW}[data-d-sheet~='staging-none']:not([data-d-sheet~='closed'])`;
const CLOSED_VIEW = `${VIEW}[data-d-sheet~='closed']`;

export const SHORT_SHEET_ANIMATION = {
  duration: 200,
  easing: "linear",
  skip: false,
};

export function skipSheetAnimations() {
  const reducedMotion = { matches: true };
  sinon
    .stub(window, "matchMedia")
    .callThrough()
    .withArgs("(prefers-reduced-motion: reduce)")
    .returns(reducedMotion);
  return reducedMotion;
}

export function setupSheetLayout(hooks) {
  let transform;

  hooks.beforeEach(() => {
    // WebKit can pin a sticky sheet to its open position under QUnit's half-scale transform.
    const { style } = getRootElement();
    transform = style.transform;
    style.transform = "none";
  });

  hooks.afterEach(() => {
    getRootElement().style.transform = transform;
  });
}

export async function withWebKitThemeColor(callback) {
  sinon.stub(capabilities, "isWebKit").value(true);
  sinon.stub(capabilities, "isStandaloneWithBlackTranslucent").get(() => false);

  const meta = document.createElement("meta");
  meta.name = "theme-color";
  meta.content = "#fff";
  document.head.prepend(meta);
  try {
    await callback(meta);
  } finally {
    meta.remove();
  }
}

export function renderSheet(
  Preset,
  { onClosed, onPresentedChange, presented } = {}
) {
  return render(
    <template>
      <Preset
        @onClosed={{onClosed}}
        @onPresentedChange={{onPresentedChange}}
        @presented={{presented.value}}
        as |sheet|
      >
        <sheet.Trigger class="open-sheet">Open</sheet.Trigger>
        <sheet.Content as |content|>
          <p>Content</p>
          <content.Trigger class="dismiss-sheet" @action="dismiss">
            Close
          </content.Trigger>
        </sheet.Content>
      </Preset>
    </template>
  );
}

export async function waitForSheetOpen({ count } = {}) {
  await waitFor(OPEN_VIEW, { count, timeout: 3000 });
  await settledAfterFrame();
}

export function assertSheetOpen(assert, message) {
  assert.dom(OPEN_VIEW).exists(message);
}

export async function assertSheetCollapsed(assert) {
  const view = await waitFor(CLOSED_VIEW, { timeout: 3000 });
  const { width, height } = view.getBoundingClientRect();
  assert.true(width <= 1, "the pending sheet width is collapsed");
  assert.true(height <= 1, "the pending sheet height is collapsed");
}

export function useSheetUnmountClock() {
  // Keep the exit frames and input events on real time. Advance only after collapse.
  const clock = sinon.useFakeTimers({
    toFake: ["setTimeout", "clearTimeout"],
    shouldAdvanceTime: true,
  });

  return async () => {
    try {
      const view = await waitFor(CLOSED_VIEW, { timeout: 3000 });
      clock.tick(3000);
      await settled();
      await waitUntil(() => !view.isConnected);
    } finally {
      clock.restore();
    }
  };
}

export function testControlledSheet(Preset, selector) {
  return async function (assert) {
    skipSheetAnimations();
    const presented = tracked(false);
    const changes = [];
    await renderSheet(Preset, {
      presented,
      onPresentedChange(value) {
        changes.push(value);
        presented.value = value;
      },
    });

    assert.dom(selector).doesNotExist();
    assert.false(presented.value, "rendering does not request presentation");

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.true(presented.value, "the trigger requests presentation");
    assert.dom(selector).exists();

    const finishUnmount = useSheetUnmountClock();
    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);
    assert.false(presented.value, "the controlled state is dismissed");

    await finishUnmount();

    assert.false(presented.value, "the sheet stays dismissed after unmount");
    assert.dom(selector).doesNotExist();
    assert.deepEqual(changes, [true, false], "one change per transition");
  };
}

export function testSheetDismissal(Preset, selector) {
  return async function (assert) {
    skipSheetAnimations();
    await renderSheet(Preset, { onClosed: () => assert.step("closed") });

    await click(".open-sheet");
    await waitForSheetOpen();
    const finishUnmount = useSheetUnmountClock();
    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);

    assert
      .dom(selector)
      .hasAttribute("aria-hidden", "true")
      .hasAttribute("inert");
    find(".dismiss-sheet").focus();
    assert.dom(".dismiss-sheet").isNotFocused();
    assert.verifySteps([], "the callback waits until unmount is safe");

    await finishUnmount();

    assert.dom(selector).doesNotExist();
    assert.verifySteps(["closed"], "the sheet calls @onClosed once");
  };
}

export function testSheetEscape(Preset, selector) {
  return async function (assert) {
    skipSheetAnimations();
    await renderSheet(Preset);
    await click(".open-sheet");
    await waitForSheetOpen();

    assert.dom(selector).exists();

    const finishUnmount = useSheetUnmountClock();
    await triggerKeyEvent(document, "keydown", "Escape");
    await assertSheetCollapsed(assert);
    await finishUnmount();

    assert.dom(selector).doesNotExist("Escape closes the sheet");
  };
}
