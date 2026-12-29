import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  render,
  rerender,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DSheet from "discourse/float-kit/components/d-sheet";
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
} from "discourse/tests/helpers/d-sheet-helper";
import DStack from "discourse/ui-kit/d-stack";

function isStackVisible(content) {
  const view = content?.closest(".d-stack__view");
  if (
    !view?.isConnected ||
    view.matches("[data-d-sheet~='closed']") ||
    getComputedStyle(view).opacity === "0"
  ) {
    return false;
  }

  const viewRect = view.getBoundingClientRect();
  const contentRect = content.getBoundingClientRect();
  return (
    Math.max(contentRect.left, viewRect.left) <
      Math.min(contentRect.right, viewRect.right) &&
    Math.max(contentRect.top, viewRect.top) <
      Math.min(contentRect.bottom, viewRect.bottom)
  );
}

async function openParentStack({ componentId, defaultPresented } = {}) {
  await render(
    <template>
      <DStack
        @componentId={{componentId}}
        @defaultPresented={{defaultPresented}}
        as |stack|
      >
        <stack.Trigger class="open-parent">Open</stack.Trigger>
        <stack.Content as |content|>
          <content.Title>Parent content</content.Title>
          <content.Stack as |nested|>
            <nested.Trigger class="open-nested">Open Nested</nested.Trigger>
            <nested.Content as |nestedContent|>
              <nestedContent.Title>Nested content</nestedContent.Title>
              <nestedContent.Trigger class="close-nested" @action="dismiss">
                Close Nested
              </nestedContent.Trigger>
            </nested.Content>
          </content.Stack>
        </stack.Content>
      </DStack>
    </template>
  );

  if (!defaultPresented) {
    await click(".open-parent");
  }
  await waitForSheetOpen();

  const parentView = find(".d-stack__view");
  const parentContent = find(".d-stack__content");
  await waitUntil(() => isStackVisible(parentContent), {
    timeout: 3000,
  });

  return { parentView, parentContent };
}

module("Integration | ui-kit | DStack", function (hooks) {
  setupRenderingTest(hooks);

  test("opens when trigger is clicked", async function (assert) {
    skipSheetAnimations();
    await renderSheet(DStack);

    assert.dom(".d-stack__view").doesNotExist("the stack starts closed");

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.dom(".d-stack__view").isVisible("the settled stack remains visible");
    assert.notStrictEqual(
      getComputedStyle(find(".d-stack__view")).opacity,
      "0",
      "the settled stack remains opaque"
    );
  });

  test("opens by default with @defaultPresented", async function (assert) {
    await render(
      <template>
        <DStack @defaultPresented={{true}} as |stack|>
          <stack.Content>Content</stack.Content>
        </DStack>
      </template>
    );

    await waitFor(".d-stack__view");

    assert
      .dom(".d-stack__view")
      .hasAttribute("role", "dialog", "the stack preset is a dialog");
  });

  test(
    "controlled mode with @presented and @onPresentedChange",
    testControlledSheet(DStack, ".d-stack__view")
  );

  test(
    "the dismiss trigger collapses the sheet and calls @onClosed after unmount",
    testSheetDismissal(DStack, ".d-stack__view")
  );

  test("closes on escape key", testSheetEscape(DStack, ".d-stack__view"));

  test("renders backdrop when open", async function (assert) {
    await renderSheet(DStack);

    await click(".open-sheet");
    await waitFor(".d-stack__view");

    assert.dom(".d-stack__view").exists("the stack opens");
    assert.dom("[data-d-sheet~='backdrop']").exists("the backdrop renders");
  });

  test("tracks based on viewport width", async function (assert) {
    await renderSheet(DStack);

    await click(".open-sheet");
    await waitFor(".d-stack__view");

    const expectedTrack = window.matchMedia("(min-width: 700px)").matches
      ? "right"
      : "bottom";
    assert
      .dom(`[data-d-sheet~='view'][data-d-sheet~='${expectedTrack}']`)
      .exists("the stack opens along the viewport's track");
  });

  test("nested stack opens on top of parent", async function (assert) {
    skipSheetAnimations();
    await openParentStack();

    assert
      .dom(".d-stack__view")
      .exists({ count: 1 }, "only the parent is open");

    await click(".open-nested");
    await waitFor(".close-nested");

    assert
      .dom(".d-stack__view")
      .exists({ count: 2 }, "both stacks are mounted");
    for (const selector of [".open-nested", ".close-nested"]) {
      const dialog = find(selector).closest('[role="dialog"]');
      assert
        .dom(dialog.querySelector("h2"))
        .hasAttribute(
          "id",
          dialog.getAttribute("aria-labelledby"),
          "each dialog references its own title"
        );
    }
  });

  test("nested stack registers its component ID", async function (assert) {
    skipSheetAnimations();
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");
    await openParentStack({
      componentId: "registered-parent-stack",
      defaultPresented: true,
    });

    const controlledSheetId =
      find(".open-nested").getAttribute("aria-controls");
    await click(".open-nested");
    await waitForSheetOpen({ count: 2 });

    const previousController = sheetLayerStore.findContainingSheet(
      find(".close-nested")
    );
    const nestedRoot = previousController.rootComponent;
    const { componentId } = nestedRoot.args;
    assert.strictEqual(
      previousController.id,
      controlledSheetId,
      "the trigger opens its target"
    );
    assert.notStrictEqual(
      componentId,
      "registered-parent-stack",
      "the nested sheet has its own ID"
    );
    assert.strictEqual(
      sheetLayerStore.getRootByComponentId(componentId),
      nestedRoot,
      "the nested component ID resolves through sheet-layer-store"
    );

    const finishUnmount = useSheetUnmountClock();
    await click(".close-nested");
    await finishUnmount();

    assert
      .dom(".d-stack__view")
      .exists({ count: 1 }, "only the parent remains");
    assert.notStrictEqual(
      nestedRoot.sheet,
      previousController,
      "the nested root replaces its closed controller"
    );
    assert.strictEqual(
      sheetLayerStore.getRootByComponentId(componentId),
      nestedRoot,
      "the component ID keeps resolving after controller replacement"
    );
    assert
      .dom(".open-nested")
      .hasAttribute(
        "aria-controls",
        nestedRoot.sheet.id,
        "the trigger resolves the replacement controller"
      );
  });

  test("closing nested stack returns to parent", async function (assert) {
    const reducedMotion = skipSheetAnimations();
    const { parentView, parentContent } = await openParentStack();
    reducedMotion.matches = false;
    const parentScrollContainer = parentContent.closest(
      "[data-d-sheet~='scroll-container']"
    );
    assert
      .dom(parentView)
      .hasAttribute(
        "data-d-sheet",
        /right/,
        "the desktop stack opens horizontally"
      );
    assert.notStrictEqual(
      find(".open-nested").getAttribute("aria-controls"),
      parentView.id,
      "the nested trigger targets its own sheet"
    );
    assert
      .dom(".open-nested", parentContent)
      .exists("the nested trigger remains inside the parent content");

    let disappeared;
    let nestedWasVisible = false;
    let monitorFrame;
    const checkFrame = () => {
      if (
        !parentScrollContainer.isConnected ||
        !isStackVisible(parentContent)
      ) {
        disappeared = "parent";
        return;
      }

      const visible = isStackVisible(
        find(".close-nested")?.closest(".d-stack__content")
      );
      if (nestedWasVisible && !visible) {
        disappeared = "nested";
        return;
      }
      nestedWasVisible ||= visible;
      monitorFrame = requestAnimationFrame(checkFrame);
    };

    monitorFrame = requestAnimationFrame(checkFrame);
    try {
      await click(".open-nested");
      await waitForSheetOpen({ count: 2 });
    } finally {
      cancelAnimationFrame(monitorFrame);
    }

    assert.true(nestedWasVisible, "the nested content comes into view");
    assert.strictEqual(
      disappeared,
      undefined,
      "neither stack disappears during nested opening"
    );
    assert.false(
      parentView.matches("[data-d-sheet~='closed']"),
      "the parent remains open after nested presentation"
    );
    assert.dom(".d-stack__view").exists({ count: 2 }, "both stacks are open");

    const nestedView = find(".close-nested").closest(".d-stack__view");
    const finishUnmount = useSheetUnmountClock();
    await click(".close-nested");
    await assertSheetCollapsed(assert);

    assert.true(
      nestedView.matches("[data-d-sheet~='closed']"),
      "the nested sheet closes"
    );
    assert
      .dom(".d-stack__view")
      .exists({ count: 2 }, "the nested view remains mounted while pending");
    assert.false(
      parentView.matches("[data-d-sheet~='closed']"),
      "the parent remains open"
    );

    await finishUnmount();

    assert
      .dom(".d-stack__view")
      .exists({ count: 1 }, "only the parent remains after pending closes");
    assert.false(
      parentView.matches("[data-d-sheet~='closed']"),
      "the parent is still open after the nested sheet unmounts"
    );
  });

  test("forwards attributes to the root", async function (assert) {
    await render(
      <template>
        <DStack class="custom-stack-root" data-test-stack-root />
      </template>
    );

    assert
      .dom("[data-d-sheet~='root']")
      .hasClass("custom-stack-root", "custom classes are forwarded")
      .hasAttribute(
        "data-test-stack-root",
        "",
        "custom attributes are forwarded"
      );
  });

  test("exports a stack outlet", async function (assert) {
    await render(
      <template>
        <DSheet.Stack.Root as |stack|>
          <stack.Outlet class="custom-stack-outlet">
            Main content
          </stack.Outlet>
        </DSheet.Stack.Root>
      </template>
    );

    assert
      .dom("[data-d-sheet-stack~='outlet'].custom-stack-outlet")
      .hasText("Main content", "the yielded stack outlet renders");
  });

  test("renders the stack root and preserves consumer tokens", async function (assert) {
    await render(
      <template>
        <DSheet.Stack.Root
          class="custom-stack-provider"
          data-d-sheet-stack="consumer-root"
          data-test-stack-provider
          as |stack|
        >
          <stack.Outlet data-d-sheet-stack="consumer-outlet">
            Main content
          </stack.Outlet>
        </DSheet.Stack.Root>
      </template>
    );

    assert
      .dom(".custom-stack-provider[data-d-sheet-stack~='root']")
      .hasAttribute(
        "data-d-sheet-stack",
        /consumer-root/,
        "the stack root merges consumer and structural tokens"
      )
      .hasAttribute(
        "data-test-stack-provider",
        "",
        "the stack root forwards attributes"
      );
    assert
      .dom("[data-d-sheet-stack~='outlet']")
      .hasAttribute(
        "data-d-sheet-stack",
        /consumer-outlet/,
        "the stack outlet preserves consumer tokens"
      );
  });

  test("removing an old stack root keeps its replacement active", async function (assert) {
    const showOriginal = tracked(true);
    const showReplacement = tracked(false);
    const registry = this.owner.lookup("service:sheet-stack-registry");

    await render(
      <template>
        {{#if showOriginal.value}}
          <DSheet.Stack.Root @componentId="shared-stack" />
        {{/if}}
        {{#if showReplacement.value}}
          <DSheet.Stack.Root @componentId="shared-stack" />
        {{/if}}
      </template>
    );

    const stack = registry.stacks.get("shared-stack");
    showReplacement.value = true;
    await rerender();
    showOriginal.value = false;
    await rerender();

    assert.strictEqual(
      registry.stacks.get("shared-stack"),
      stack,
      "the replacement retains the original stack"
    );

    showReplacement.value = false;
    await rerender();
    assert.false(
      registry.stacks.has("shared-stack"),
      "the current owner releases the stack"
    );
  });

  test("an external outlet follows a stack that mounts later or remounts", async function (assert) {
    const stackId = "external-outlet-stack";
    const registry = this.owner.lookup("service:sheet-stack-registry");
    const stackingAnimation = { opacity: [1, 0] };

    await render(
      <template>
        <DSheet.Stack.Outlet
          class="external-outlet"
          @forComponent={{stackId}}
          @stackingAnimation={{stackingAnimation}}
        >
          Main content
        </DSheet.Stack.Outlet>
      </template>
    );

    registry.registerStack({ id: stackId });
    await rerender();
    registry.stacks.get(stackId).aggregatedStackingCallback(0.25);
    assert
      .dom(".external-outlet")
      .hasStyle(
        { opacity: "0.75" },
        "the outlet animates when its stack becomes available"
      );

    registry.unregisterStack(stackId);
    await rerender();
    assert
      .dom(".external-outlet")
      .hasStyle(
        { opacity: "1" },
        "removing the stack restores the original opacity"
      );

    registry.registerStack({ id: stackId });
    await rerender();
    registry.stacks.get(stackId).aggregatedStackingCallback(0.5);
    assert
      .dom(".external-outlet")
      .hasStyle(
        { opacity: "0.5" },
        "the replacement stack controls the same outlet"
      );
    registry.unregisterStack(stackId);
  });

  test("keeps stack outlet animation registration stable while staging changes", async function (assert) {
    const stackId = "stable-animation-stack";
    const stackingAnimation = { opacity: [1, 0] };
    const registry = this.owner.lookup("service:sheet-stack-registry");

    await render(
      <template>
        <DSheet.Stack.Root @componentId={{stackId}} as |stack|>
          <stack.Outlet @stackingAnimation={{stackingAnimation}}>
            Main content
          </stack.Outlet>
        </DSheet.Stack.Root>
      </template>
    );

    const registeredStack = registry.stacks.get(stackId);
    const [initialRegistration] = registeredStack.stackingAnimations;

    const sheet = { phase: "opening" };
    registry.registerSheetWithStack(stackId, sheet);
    registry.activate(sheet);
    await rerender();

    assert
      .dom("[data-d-sheet-stack~='outlet']")
      .hasAttribute(
        "data-d-sheet-stack",
        /animating/,
        "the outlet reflects the staging update"
      );
    assert.strictEqual(
      registeredStack.stackingAnimations.size,
      1,
      "the outlet keeps one animation registration"
    );
    assert.true(
      registeredStack.stackingAnimations.has(initialRegistration),
      "the staging-only render does not replace the animation registration"
    );
    registry.unregisterSheetFromStack(sheet);
  });

  test("stack animation temporarily disables descendant scroll ports", async function (assert) {
    const stackId = "scroll-suppression-stack";
    const registry = this.owner.lookup("service:sheet-stack-registry");

    await render(
      <template>
        <DSheet.Stack.Root @componentId={{stackId}} as |stack|>
          <stack.Outlet style="--d-scroll-ua-scrollbar-thickness: 13px;">
            <div
              class="vertical-scroll-port"
              data-d-scroll="scroll-container axis-y overflow-y"
              style="overflow-y: auto;"
            ></div>
            <div
              class="horizontal-scroll-port"
              data-d-scroll="scroll-container axis-x overflow-x native-scrollbar"
              style="overflow-x: auto;"
            ></div>
          </stack.Outlet>
        </DSheet.Stack.Root>
      </template>
    );

    assert
      .dom(".vertical-scroll-port")
      .hasStyle(
        { overflowY: "auto" },
        "the scroll port is enabled while the stack is idle"
      );

    const sheet = { phase: "opening" };
    registry.registerSheetWithStack(stackId, sheet);
    registry.activate(sheet);
    await rerender();

    assert
      .dom("[data-d-sheet-stack~='outlet']")
      .hasAttribute(
        "data-d-sheet-stack",
        /animating/,
        "the stack outlet exposes the global animation state"
      );
    assert
      .dom(".vertical-scroll-port")
      .hasStyle(
        { overflowY: "hidden", overflowAnchor: "none", paddingRight: "13px" },
        "the vertical port stops scrolling and anchoring but keeps its scrollbar space"
      );
    assert
      .dom(".horizontal-scroll-port")
      .hasStyle(
        { paddingBottom: "13px" },
        "the hidden horizontal scrollbar keeps its layout space"
      );

    registry.unregisterSheetFromStack(sheet);
    await rerender();

    assert
      .dom(".vertical-scroll-port")
      .hasStyle(
        { overflowY: "auto" },
        "the scroll port is restored when animation settles"
      );
  });

  test("caches content stacking animation until tracks change", async function (assert) {
    const renderVersion = tracked(0);
    const stackMediaQuery = new EventTarget();
    stackMediaQuery.matches = false;
    sinon
      .stub(window, "matchMedia")
      .callThrough()
      .withArgs("(min-width: 700px)")
      .returns(stackMediaQuery);

    await render(
      <template>
        <DStack
          data-render-version={{renderVersion.value}}
          @componentId="cached-animation-stack"
          @defaultPresented={{true}}
          as |stack|
        >
          <stack.Content>Content</stack.Content>
        </DStack>
      </template>
    );

    await waitFor(".d-stack__content");

    const { sheet } = this.owner
      .lookup("service:sheet-layer-store")
      .getRootByComponentId("cached-animation-stack");
    const [initialRegistration] = sheet.stackingAnimations;

    assert.true(
      "translateY" in initialRegistration.config,
      "the initial mobile animation follows the vertical track"
    );

    renderVersion.value++;
    await rerender();

    assert.true(
      sheet.stackingAnimations.has(initialRegistration),
      "an unrelated render keeps the animation registration"
    );
    assert.strictEqual(
      sheet.stackingAnimations.size,
      1,
      "an unrelated render keeps exactly one animation registration"
    );

    stackMediaQuery.matches = true;
    stackMediaQuery.dispatchEvent(new Event("change"));
    await rerender();

    assert.strictEqual(
      sheet.stackingAnimations.size,
      1,
      "a track change still leaves one animation registration"
    );
    assert.false(
      sheet.stackingAnimations.has(initialRegistration),
      "a track change replaces the cached animation registration"
    );
    const [replacement] = sheet.stackingAnimations;
    assert.true(
      "translateX" in replacement.config,
      "the replacement animation follows the horizontal track"
    );
  });
});
