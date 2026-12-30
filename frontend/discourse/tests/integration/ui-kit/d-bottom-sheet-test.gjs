import {
  click,
  find,
  focus,
  render,
  rerender,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  assertSheetCollapsed,
  renderSheet,
  setupSheetLayout,
  skipSheetAnimations,
  testControlledSheet,
  testSheetDismissal,
  testSheetEscape,
  waitForSheetOpen,
  withWebKitThemeColor,
} from "discourse/tests/helpers/d-sheet-helper";
import DBottomSheet from "discourse/ui-kit/d-bottom-sheet";
import DCard from "discourse/ui-kit/d-card";
import DStack from "discourse/ui-kit/d-stack";

module("Integration | ui-kit | DBottomSheet", function (hooks) {
  setupRenderingTest(hooks);
  setupSheetLayout(hooks);

  test("opens when trigger is clicked", async function (assert) {
    skipSheetAnimations();
    await renderSheet(DBottomSheet);

    assert.dom(".d-bottom-sheet__view").doesNotExist("the sheet starts closed");

    await click(".open-sheet");
    await waitForSheetOpen();

    assert
      .dom("[data-d-sheet~='view']")
      .isVisible("the settled bottom sheet remains visible");
    assert.dom("[data-d-sheet~='backdrop']").isVisible();
    assert.notStrictEqual(
      getComputedStyle(find(".d-bottom-sheet__view")).opacity,
      "0",
      "the settled bottom sheet remains opaque"
    );
  });

  test("opens by default with @defaultPresented", async function (assert) {
    await render(
      <template>
        <DBottomSheet @defaultPresented={{true}} as |bs|>
          <bs.Content class="settings" as |content|>
            <content.Title>Settings</content.Title>
            <content.Description>Choose your preferences</content.Description>
          </bs.Content>
        </DBottomSheet>
      </template>
    );

    const dialog = await waitFor(
      ".settings[aria-labelledby][aria-describedby]"
    );
    assert.dom(dialog).hasAttribute("role", "dialog");
    assert
      .dom(dialog.querySelector("h2"))
      .hasAttribute("id", dialog.getAttribute("aria-labelledby"))
      .hasText("Settings");
    assert
      .dom(dialog.querySelector("p"))
      .hasAttribute("id", dialog.getAttribute("aria-describedby"))
      .hasText("Choose your preferences");
  });

  test("does not leave a color for Safari to sample after closing", async function (assert) {
    sinon.stub(capabilities, "isWebKit").value(true);
    skipSheetAnimations();
    await renderSheet(DBottomSheet);
    await click(".open-sheet");
    await waitForSheetOpen();

    assert
      .dom("[data-d-sheet='bottom-color-fade']")
      .hasStyle({ display: "block", position: "fixed" });

    await click(".dismiss-sheet");
    await waitFor(".d-bottom-sheet__view[data-d-sheet~='closed']", {
      timeout: 3000,
    });

    assert
      .dom("[data-d-sheet='bottom-color-fade']")
      .hasStyle({ display: "none" });
    assert
      .dom("[data-d-sheet='bottom-color-border']")
      .hasStyle({ display: "none" });
    assert.dom(".open-sheet").isFocused("focus returns to the trigger");
  });

  test("opens and closes with other sheet roots mounted", async function (assert) {
    skipSheetAnimations();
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
      ".d-bottom-sheet__view[data-d-sheet~='closed']",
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

  test(
    "controlled mode with @presented and @onPresentedChange",
    testControlledSheet(DBottomSheet, ".d-bottom-sheet__view")
  );

  test(
    "the dismiss trigger collapses the sheet and calls @onClosed after unmount",
    testSheetDismissal(DBottomSheet, ".d-bottom-sheet__view")
  );

  test(
    "closes on escape key",
    testSheetEscape(DBottomSheet, ".d-bottom-sheet__view")
  );

  test("the WebKit backdrop dims the theme color until dismissal", async function (assert) {
    skipSheetAnimations();
    await withWebKitThemeColor(async (meta) => {
      await renderSheet(DBottomSheet);
      await click(".open-sheet");
      await waitForSheetOpen();

      assert.strictEqual(
        meta.content,
        "rgb(171,171,171)",
        "the backdrop dims white by a third"
      );

      await click(".dismiss-sheet");
      await assertSheetCollapsed(assert);
      await waitUntil(() => meta.content === "rgb(255,255,255)", {
        timeoutMessage:
          "dismissal should restore the original white theme color",
      });
    });
  });

  test("a standalone WebKit app with a translucent status bar keeps its theme color", async function (assert) {
    skipSheetAnimations();
    const standalone = Object.getOwnPropertyDescriptor(navigator, "standalone");
    const tags = [
      ["viewport", "width=device-width, viewport-fit=cover"],
      ["apple-mobile-web-app-capable", "yes"],
      ["apple-mobile-web-app-status-bar-style", "black-translucent"],
    ].map(([name, content]) =>
      Object.assign(document.createElement("meta"), { name, content })
    );

    Object.defineProperty(navigator, "standalone", {
      configurable: true,
      value: true,
    });
    try {
      document.head.prepend(...tags);
      await withWebKitThemeColor(async (meta) => {
        await renderSheet(DBottomSheet);
        await click(".open-sheet");
        await waitForSheetOpen();

        assert.strictEqual(meta.content, "#fff");
        assert.dom("[data-d-sheet~='backdrop']").hasStyle({ opacity: "0.33" });
      });
    } finally {
      for (const tag of tags) {
        tag.remove();
      }
      if (standalone) {
        Object.defineProperty(navigator, "standalone", standalone);
      } else {
        delete navigator.standalone;
      }
    }
  });

  test("@expandable shows expandable sheet", async function (assert) {
    skipSheetAnimations();
    await render(
      <template>
        <DBottomSheet @expandable={{true}} as |bs|>
          <bs.Trigger>Open</bs.Trigger>
          <bs.Content aria-label="Items">
            <p>Content</p>
          </bs.Content>
        </DBottomSheet>
      </template>
    );

    await click(".btn");
    await waitForSheetOpen();

    assert.dom("[data-d-sheet~='view']").exists("the sheet opens");
    assert
      .dom(".d-bottom-sheet__content.--expandable")
      .exists("the content is expandable");
    assert
      .dom(".d-bottom-sheet__view.--expandable")
      .hasAttribute("aria-label", "Items")
      .hasStyle({ top: "0px" }, "the expandable View starts at the top");

    const view = find(".d-bottom-sheet__view");
    assert.true(
      view.getBoundingClientRect().bottom > window.innerHeight,
      "the expandable View extends below the layout viewport"
    );
  });

  test("an expanded sheet reopens at its initial height", async function (assert) {
    skipSheetAnimations();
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
      find(".d-bottom-sheet__content").getBoundingClientRect().top;
    const initialTop = sheetTop();

    await click(".d-bottom-sheet__handle");
    await waitFor(".d-bottom-sheet__handle[aria-expanded='true']");
    assert.true(sheetTop() < initialTop, "the sheet expands");

    await click(".d-bottom-sheet__handle");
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
    skipSheetAnimations();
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

    await click(".d-bottom-sheet__handle");
    await waitFor("[data-expanded]");

    await focus(".keyboard-target");
    sheet.notifyTravel(0.5, [2, 1]);

    assert
      .dom(".d-bottom-sheet__view")
      .isFocused("travel from the expanded detent moves focus to the View");
  });

  test("a non-expandable sheet allows scrolling at its only detent", async function (assert) {
    skipSheetAnimations();
    await render(
      <template>
        <DBottomSheet @defaultPresented={{true}} as |bs|>
          <bs.Content as |content|>
            <h2 class="list-heading">Messages</h2>
            <content.ScrollArea>
              <div style="height: 200vh;">Long list</div>
            </content.ScrollArea>
          </bs.Content>
        </DBottomSheet>
      </template>
    );
    await waitForSheetOpen();

    const list = find(
      ".d-bottom-sheet__scroll-view [data-d-scroll~='scroll-container']"
    );
    assert
      .dom(list)
      .hasStyle(
        { overflowY: "auto" },
        "the sheet does not block list gestures"
      );
    const heading = find(".list-heading").getBoundingClientRect();
    assert.true(heading.top >= 0, "the heading remains in the viewport");
    assert.true(
      list.getBoundingClientRect().top >= heading.bottom,
      "the scroll area starts below the heading"
    );
    list.scrollTo({ top: 100, behavior: "instant" });
    assert.strictEqual(list.scrollTop, 100, "the long list scrolls");
  });

  test("a short scroll area keeps the sheet at its natural height", async function (assert) {
    skipSheetAnimations();
    await render(
      <template>
        <DBottomSheet @defaultPresented={{true}} as |bs|>
          <bs.Content as |content|>
            <content.ScrollArea>
              <p>One message</p>
            </content.ScrollArea>
          </bs.Content>
        </DBottomSheet>
      </template>
    );
    await waitForSheetOpen();

    const content = find(".d-bottom-sheet__content");
    assert.true(
      content.offsetHeight < window.innerHeight / 2,
      "the scroll area does not stretch short content to fill the viewport"
    );
  });

  test("the list accepts the next swipe as soon as the sheet reaches full height", async function (assert) {
    skipSheetAnimations();
    await render(
      <template>
        <DBottomSheet
          @componentId="scroll-sheet"
          @defaultPresented={{true}}
          @expandable={{true}}
          as |bs|
        >
          <bs.Content as |content|>
            <input aria-label="Search" />
            <content.ScrollArea>
              <div style="height: 200vh;">Long list</div>
            </content.ScrollArea>
          </bs.Content>
        </DBottomSheet>
      </template>
    );
    await waitForSheetOpen();

    const { sheet } = this.owner
      .lookup("service:sheet-layer-store")
      .getRootByComponentId("scroll-sheet");
    const list = find(
      ".d-bottom-sheet__scroll-view [data-d-scroll~='scroll-container']"
    );
    assert.dom(sheet.scrollContainer).hasStyle({ overscrollBehaviorY: "none" });

    sheet.setSegment([1, 2]);
    await rerender();
    assert.dom(list).hasStyle({ overflowY: "hidden" });

    sheet.setSegment([2, 2]);
    await rerender();
    assert.dom(list).hasStyle({ overflowY: "auto" });
    list.scrollTo({ top: 100, behavior: "instant" });
    assert.strictEqual(list.scrollTop, 100);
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
    const view = await waitFor(".d-bottom-sheet__scroll-view");
    const root = find(".d-bottom-sheet__scroll-root");
    const rootHeight = root.getBoundingClientRect().height;

    assert.true(rootHeight > 0, "the Scroll Root receives the expandable row");
    assert.strictEqual(
      view.getBoundingClientRect().height,
      rootHeight,
      "the Scroll View fills its Root boundary"
    );
  });
});
