import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  render,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import DCard from "discourse/float-kit/components/d-card";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  assertSheetCollapsed,
  renderSheet,
  waitForSheetOpen,
  waitForSheetUnmount,
} from "discourse/tests/helpers/d-sheet-helper";

module("Integration | Component | FloatKit | DCard", function (hooks) {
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
    await render(
      <template>
        <DCard @defaultPresented={{true}} as |card|>
          <card.Content>Content</card.Content>
        </DCard>
      </template>
    );

    await waitForSheetOpen();

    assert
      .dom(".d-card")
      .hasAttribute("role", "dialog", "the card preset is a dialog")
      .isVisible("the settled card remains visible");
    assert.notStrictEqual(
      getComputedStyle(find(".d-card")).opacity,
      "0",
      "the settled card remains opaque"
    );
  });

  test("closes when dismiss trigger is clicked", async function (assert) {
    await renderSheet(DCard);

    await click(".open-sheet");
    await waitForSheetOpen();
    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);

    assert
      .dom(".d-card")
      .hasAttribute(
        "aria-hidden",
        "true",
        "the pending card is hidden from assistive technology"
      );
    assert
      .dom(".dismiss-sheet")
      .hasAttribute(
        "tabindex",
        "-1",
        "pending card actions are removed from the tab order"
      );

    await waitForSheetUnmount();

    assert.dom(".d-card").doesNotExist("the dismissed card unmounts");
  });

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

  test("controlled mode with @presented and @onPresentedChange", async function (assert) {
    const presented = tracked(false);
    const changes = [];
    const onPresentedChange = (value) => {
      changes.push(value);
      presented.value = value;
    };

    await renderSheet(DCard, { presented, onPresentedChange });

    assert.dom(".d-card").doesNotExist("the card starts closed");
    assert.false(presented.value, "rendering does not request presentation");

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.true(presented.value, "the trigger requests presentation");
    assert.dom(".d-card").exists("the controlled card opens");

    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);

    assert.false(presented.value, "the controlled state is dismissed");

    await waitForSheetUnmount();

    assert.false(presented.value, "the card stays dismissed after unmount");
    assert.dom(".d-card").doesNotExist("the dismissed card unmounts");
    assert.deepEqual(
      changes,
      [true, false],
      "controlled mode emits a single change for each state transition"
    );
  });

  test("yielded actions open and close through the root lifecycle", async function (assert) {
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

    await click(".dismiss-btn");
    await assertSheetCollapsed(assert);
    await waitForSheetUnmount();

    assert
      .dom(".d-card")
      .doesNotExist("the yielded dismiss action closes the card");
  });

  test("closes on escape key", async function (assert) {
    await renderSheet(DCard);

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.dom(".d-card").exists("the card opens");

    await triggerKeyEvent(document, "keydown", "Escape");
    await assertSheetCollapsed(assert);
    await waitForSheetUnmount();

    assert.dom(".d-card").doesNotExist("Escape closes the card");
  });

  test("@onClosed is called when sheet closes", async function (assert) {
    await renderSheet(DCard, { onClosed: () => assert.step("closed") });

    await click(".open-sheet");
    await waitForSheetOpen();
    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);

    assert.verifySteps([], "the callback waits until unmount is safe");

    await waitForSheetUnmount();

    assert.verifySteps(["closed"], "the card calls @onClosed once");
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
