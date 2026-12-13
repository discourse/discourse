import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  focus,
  render,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DBottomSheet from "discourse/float-kit/components/d-bottom-sheet";
import DCard from "discourse/float-kit/components/d-card";
import DStack from "discourse/float-kit/components/d-stack";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  assertSheetCollapsed,
  renderSheet,
  waitForSheetOpen,
  waitForSheetUnmount,
} from "discourse/tests/helpers/d-sheet-helper";

module("Integration | Component | FloatKit | DBottomSheet", function (hooks) {
  setupRenderingTest(hooks);

  test("opens when trigger is clicked", async function (assert) {
    await renderSheet(DBottomSheet);

    assert.dom(".bottom-sheet__view").doesNotExist("the sheet starts closed");

    await click(".open-sheet");
    await waitForSheetOpen();

    assert
      .dom("[data-d-sheet~='view']")
      .isVisible("the settled bottom sheet remains visible");
    assert.notStrictEqual(
      getComputedStyle(find(".bottom-sheet__view")).opacity,
      "0",
      "the settled bottom sheet remains opaque"
    );
  });

  test("opens by default with @defaultPresented", async function (assert) {
    await render(
      <template>
        <DBottomSheet @defaultPresented={{true}} as |bs|>
          <bs.Content>Content</bs.Content>
        </DBottomSheet>
      </template>
    );

    await waitFor("[data-d-sheet~='view']");

    assert
      .dom("[data-d-sheet~='view']")
      .hasAttribute("role", "dialog", "the bottom-sheet preset is a dialog");
  });

  test("closes when dismiss trigger is clicked", async function (assert) {
    await renderSheet(DBottomSheet);

    await click(".open-sheet");
    await waitForSheetOpen();
    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);
    await waitForSheetUnmount();

    assert
      .dom(".bottom-sheet__view")
      .doesNotExist("the dismissed sheet unmounts");
  });

  test("opens and closes with other sheet roots mounted", async function (assert) {
    await render(
      <template>
        <DBottomSheet as |bs|>
          <bs.Trigger class="open-bottom-sheet">Open Bottom Sheet</bs.Trigger>
          <bs.Content as |content|>
            <p>Bottom sheet content here</p>
            <content.Trigger
              class="close-bottom-sheet"
              @action="dismiss"
            >Close</content.Trigger>
          </bs.Content>
        </DBottomSheet>

        <DCard as |card|>
          <card.Trigger class="open-card">Open Card</card.Trigger>
          <card.Content>Card content</card.Content>
        </DCard>

        <DStack as |stack|>
          <stack.Trigger class="open-stack">Open Stack</stack.Trigger>
          <stack.Content>Stack content</stack.Content>
        </DStack>
      </template>
    );

    await click(".open-bottom-sheet");
    await waitForSheetOpen();
    await click(".close-bottom-sheet");
    const closedSheet = await waitFor(
      ".bottom-sheet__view[data-d-sheet~='closed']",
      {
        timeout: 3000,
      }
    );

    assert
      .dom(closedSheet)
      .exists("the bottom sheet closes without reopening")
      .doesNotHaveAttribute(
        "aria-modal",
        "the pending View is no longer exposed as the active modal"
      );
    assert.dom(".open-card").exists("the adjacent card root remains mounted");
    assert.dom(".open-stack").exists("the adjacent stack root remains mounted");
    assert
      .dom("[inert] .open-card, .open-card[inert]")
      .doesNotExist("the page is interactive as soon as the sheet closes");
    assert.notStrictEqual(
      document.body.style.overflow,
      "hidden",
      "the page scroll lock is released as soon as the sheet closes"
    );

    await click(".open-card");
    await waitFor(".d-card:not([data-d-sheet~='closed'])", { timeout: 3000 });

    assert
      .dom(".d-card:not([data-d-sheet~='closed'])")
      .exists("another sheet can be opened during the closed pending window");
  });

  test("renders backdrop when open", async function (assert) {
    await renderSheet(DBottomSheet);

    await click(".open-sheet");
    await waitFor(".bottom-sheet__view");

    assert.dom(".bottom-sheet__view").exists("the sheet opens");
    assert.dom("[data-d-sheet~='backdrop']").exists("the backdrop renders");
  });

  test("uses automatic theme-color dimming", async function (assert) {
    const themeColorManager = this.owner.lookup("service:theme-color-manager");
    const captureUnderlyingColor = sinon
      .stub(themeColorManager, "getAndStoreUnderlyingThemeColorAsRGBArray")
      .returns(false);

    sinon.stub(capabilities, "isWebKit").value(true);
    sinon
      .stub(capabilities, "isStandaloneWithBlackTranslucent")
      .get(() => false);

    await render(
      <template>
        <DBottomSheet @defaultPresented={{true}} as |bs|>
          <bs.Content>Content</bs.Content>
        </DBottomSheet>
      </template>
    );

    await waitUntil(() => captureUnderlyingColor.called, { timeout: 3000 });

    assert.true(
      captureUnderlyingColor.calledOnce,
      "the preset enables the WebKit theme-color dimming overlay"
    );
  });

  test("controlled mode with @presented and @onPresentedChange", async function (assert) {
    const presented = tracked(false);
    const onPresentedChange = (value) => (presented.value = value);

    await renderSheet(DBottomSheet, { presented, onPresentedChange });

    assert.dom(".bottom-sheet__view").doesNotExist("the sheet starts closed");
    assert.false(presented.value, "rendering does not request presentation");

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.true(presented.value, "the trigger requests presentation");
    assert.dom(".bottom-sheet__view").exists("the controlled sheet opens");

    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);

    assert.false(presented.value, "the controlled state is dismissed");

    await waitForSheetUnmount();

    assert.false(presented.value, "the sheet stays dismissed after unmount");
    assert
      .dom(".bottom-sheet__view")
      .doesNotExist("the dismissed sheet unmounts");
  });

  test("@expandable shows expandable sheet", async function (assert) {
    await render(
      <template>
        <DBottomSheet @expandable={{true}} as |bs|>
          <bs.Trigger>Open</bs.Trigger>
          <bs.Content>
            <p>Content</p>
          </bs.Content>
        </DBottomSheet>
      </template>
    );

    await click(".btn");
    await waitForSheetOpen();

    assert.dom("[data-d-sheet~='view']").exists("the sheet opens");
    assert
      .dom(".bottom-sheet__content.--expandable")
      .exists("the content is expandable");
    assert
      .dom(".bottom-sheet__view.--expandable")
      .exists("the expandable View exposes its layout variant")
      .hasStyle({ top: "0px" }, "the expandable View starts at the top");

    const view = find(".bottom-sheet__view");
    assert.true(
      view.getBoundingClientRect().bottom > window.innerHeight,
      "the expandable View extends below the layout viewport"
    );
  });

  test("an expanded sheet reopens at its initial height", async function (assert) {
    await render(
      <template>
        <DBottomSheet @expandable={{true}} as |bs|>
          <bs.Trigger class="open-sheet">Open</bs.Trigger>
          <bs.Content>Content</bs.Content>
        </DBottomSheet>
      </template>
    );

    await click(".open-sheet");
    await waitForSheetOpen();
    const sheetTop = () =>
      find(".bottom-sheet__content").getBoundingClientRect().top;
    const initialTop = sheetTop();

    await click(".bottom-sheet__handle");
    await waitFor(".bottom-sheet__handle[aria-expanded='true']");
    assert.true(sheetTop() < initialTop, "the sheet expands");

    await click(".bottom-sheet__handle");
    await assertSheetCollapsed(assert);

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.strictEqual(
      sheetTop(),
      initialTop,
      "the initial height is restored"
    );
  });

  test("travel only dismisses the keyboard after expansion", async function (assert) {
    await render(
      <template>
        <DBottomSheet
          @componentId="keyboard-sheet"
          @defaultPresented={{true}}
          @expandable={{true}}
          as |bs|
        >
          <bs.Content as |content|>
            <input aria-label="Keyboard target" class="keyboard-target" />
            {{#if content.isExpanded}}
              <span data-expanded></span>
            {{/if}}
          </bs.Content>
        </DBottomSheet>
      </template>
    );

    await waitForSheetOpen();

    const { sheet } = this.owner
      .lookup("service:sheet-layer-store")
      .getRootByComponentId("keyboard-sheet");

    await focus(".keyboard-target");
    sheet.notifyTravel(0.5, [0, 1]);

    assert
      .dom(".keyboard-target")
      .isFocused("travel at the first detent leaves the text input focused");

    await click(".bottom-sheet__handle");
    await waitFor("[data-expanded]");

    await focus(".keyboard-target");
    sheet.notifyTravel(0.5, [2, 1]);

    assert
      .dom(".bottom-sheet__view")
      .isFocused("travel from the expanded detent moves focus to the View");
  });

  test("expandable scroll areas fill the Root layout boundary", async function (assert) {
    await render(
      <template>
        <DBottomSheet @expandable={{true}} as |bs|>
          <bs.Trigger>Open</bs.Trigger>
          <bs.Content as |content|>
            <content.ScrollArea>
              <p>Scrollable content</p>
            </content.ScrollArea>
          </bs.Content>
        </DBottomSheet>
      </template>
    );

    await click(".btn");
    const view = await waitFor(".bottom-sheet__scroll-view");
    const root = find(".bottom-sheet__scroll-root");
    const rootHeight = root.getBoundingClientRect().height;

    assert.true(rootHeight > 0, "the Scroll Root receives the expandable row");
    assert.strictEqual(
      view.getBoundingClientRect().height,
      rootHeight,
      "the Scroll View fills its Root boundary"
    );
  });

  test("@onClosed is called when sheet closes", async function (assert) {
    await renderSheet(DBottomSheet, { onClosed: () => assert.step("closed") });

    await click(".open-sheet");
    await waitForSheetOpen();
    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);

    assert.verifySteps([], "the callback waits until unmount is safe");

    await waitForSheetUnmount();

    assert.verifySteps(["closed"], "the sheet calls @onClosed once");
  });
});
