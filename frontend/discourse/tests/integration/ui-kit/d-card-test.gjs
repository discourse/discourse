import { click, find, render, waitFor, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  assertSheetCollapsed,
  renderSheet,
  skipSheetAnimations,
  testControlledSheet,
  testSheetDismissal,
  testSheetEscape,
  useSheetUnmountClock,
  waitForSheetOpen,
  withWebKitThemeColor,
} from "discourse/tests/helpers/d-sheet-helper";
import DCard from "discourse/ui-kit/d-card";

module("Integration | ui-kit | DCard", function (hooks) {
  setupRenderingTest(hooks);

  test("opens when trigger is clicked", async function (assert) {
    await renderSheet(DCard);

    assert.dom(".d-card").doesNotExist("the card starts closed");

    await click(".open-sheet");
    const card = await waitFor(".d-card");

    assert.dom(".d-card").exists("the card opens");
    assert
      .dom(".open-sheet")
      .hasAttribute("aria-controls", /.+/, "the trigger has aria-controls")
      .hasAttribute(
        "aria-controls",
        card.id,
        "the trigger targets the open card"
      );
  });

  test("opens by default with @defaultPresented", async function (assert) {
    skipSheetAnimations();
    await render(
      <template>
        <DCard @defaultPresented={{true}} as |card|>
          <card.Content aria-label="Preview">Content</card.Content>
        </DCard>
      </template>
    );

    await waitForSheetOpen();

    assert
      .dom(".d-card")
      .hasAttribute("role", "dialog", "the card preset is a dialog")
      .hasAttribute("aria-label", "Preview")
      .isVisible("the settled card remains visible");
    assert.notStrictEqual(
      getComputedStyle(find(".d-card")).opacity,
      "0",
      "the settled card remains opaque"
    );
  });

  test(
    "controlled mode with @presented and @onPresentedChange",
    testControlledSheet(DCard, ".d-card")
  );

  test(
    "the dismiss trigger collapses the sheet and calls @onClosed after unmount",
    testSheetDismissal(DCard, ".d-card")
  );

  test("closes on escape key", testSheetEscape(DCard, ".d-card"));

  test("renders backdrop when open", async function (assert) {
    await renderSheet(DCard);

    await click(".open-sheet");
    await waitUntil(
      () => find("[data-d-sheet~='backdrop']")?.style.opacity === "0.4",
      { timeout: 3000 }
    );

    assert.dom(".d-card").exists("the card opens");
    assert
      .dom("[data-d-sheet~='backdrop']")
      .hasStyle(
        { opacity: "0.4" },
        "the card applies its configured backdrop animation"
      );
  });

  test("an unsupported WebKit theme color still allows the backdrop to animate", async function (assert) {
    await withWebKitThemeColor(async (meta) => {
      const color = "color(display-p3 1 0 0)";
      meta.content = color;
      sinon.stub(console, "warn");

      await renderSheet(DCard);
      await click(".open-sheet");
      await waitForSheetOpen();

      assert
        .dom("[data-d-sheet~='backdrop']")
        .hasStyle(
          { opacity: "0.4" },
          "the card applies its configured backdrop opacity"
        );
      assert.strictEqual(meta.content, color, "the page keeps its theme color");
    });
  });

  test("yielded actions open and close through the root lifecycle", async function (assert) {
    skipSheetAnimations();
    await render(
      <template>
        <DCard as |card|>
          <button class="present-btn" type="button" {{on "click" card.present}}>
            Present
          </button>
          <button class="dismiss-btn" type="button" {{on "click" card.dismiss}}>
            Dismiss
          </button>
          <card.Content>Content</card.Content>
        </DCard>
      </template>
    );

    await click(".present-btn");
    await waitForSheetOpen();

    assert.dom(".d-card").exists("the yielded present action opens the card");

    const finishUnmount = useSheetUnmountClock();
    await click(".dismiss-btn");
    await assertSheetCollapsed(assert);
    await finishUnmount();

    assert
      .dom(".d-card")
      .doesNotExist("the yielded dismiss action closes the card");
  });

  test("uses top track by default", async function (assert) {
    await renderSheet(DCard);

    await click(".open-sheet");
    await waitFor(".d-card");

    assert
      .dom("[data-d-sheet~='view'][data-d-sheet~='top']")
      .exists("the card opens from the top");
  });

  test("forwards attributes to the root", async function (assert) {
    await render(
      <template>
        <DCard class="custom-card-root" data-test-card-root />
      </template>
    );

    assert
      .dom("[data-d-sheet~='root']")
      .hasClass("custom-card-root", "custom classes are forwarded")
      .hasAttribute(
        "data-test-card-root",
        "",
        "custom attributes are forwarded"
      );
  });
});
