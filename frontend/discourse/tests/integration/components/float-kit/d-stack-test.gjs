import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  findAll,
  render,
  rerender,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DSheet from "discourse/float-kit/components/d-sheet";
import DStack from "discourse/float-kit/components/d-stack";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  assertSheetCollapsed,
  renderSheet,
  waitForSheetOpen,
  waitForSheetUnmount,
} from "discourse/tests/helpers/d-sheet-helper";

function stackFrame(view, content) {
  const viewRect = view.getBoundingClientRect();
  const contentRect = content.getBoundingClientRect();
  const intersects =
    Math.max(contentRect.left, viewRect.left) <
      Math.min(contentRect.right, viewRect.right) &&
    Math.max(contentRect.top, viewRect.top) <
      Math.min(contentRect.bottom, viewRect.bottom);

  return {
    contentRect,
    viewRect,
    viewTokens: view.dataset.dSheet,
    visible:
      view.isConnected &&
      content.isConnected &&
      !view.matches("[data-d-sheet~='closed']") &&
      getComputedStyle(view).opacity !== "0" &&
      intersects,
  };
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
          <p>Parent content</p>
          <content.Stack as |nested|>
            <nested.Trigger class="open-nested">Open Nested</nested.Trigger>
            <nested.Content as |nestedContent|>
              <p>Nested content</p>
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
  await waitUntil(() => stackFrame(parentView, parentContent).visible, {
    timeout: 3000,
  });

  return { parentView, parentContent };
}

module("Integration | Component | FloatKit | DStack", function (hooks) {
  setupRenderingTest(hooks);

  test("opens when trigger is clicked", async function (assert) {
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

  test("closes when dismiss trigger is clicked", async function (assert) {
    await renderSheet(DStack);

    await click(".open-sheet");
    await waitForSheetOpen();
    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);
    await waitForSheetUnmount();

    assert.dom(".d-stack__view").doesNotExist("the dismissed stack unmounts");
  });

  test("renders backdrop when open", async function (assert) {
    await renderSheet(DStack);

    await click(".open-sheet");
    await waitFor(".d-stack__view");

    assert.dom(".d-stack__view").exists("the stack opens");
    assert.dom("[data-d-sheet~='backdrop']").exists("the backdrop renders");
  });

  test("controlled mode with @presented and @onPresentedChange", async function (assert) {
    const presented = tracked(false);
    const onPresentedChange = (value) => (presented.value = value);

    await renderSheet(DStack, { presented, onPresentedChange });

    assert.dom(".d-stack__view").doesNotExist("the stack starts closed");
    assert.false(presented.value, "rendering does not request presentation");

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.true(presented.value, "the trigger requests presentation");
    assert.dom(".d-stack__view").exists("the controlled stack opens");

    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);

    assert.false(presented.value, "the controlled state is dismissed");

    await waitForSheetUnmount();

    assert.false(presented.value, "the stack stays dismissed after unmount");
    assert.dom(".d-stack__view").doesNotExist("the dismissed stack unmounts");
  });

  test("closes on escape key", async function (assert) {
    await renderSheet(DStack);

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.dom(".d-stack__view").exists("the stack opens");

    await triggerKeyEvent(document, "keydown", "Escape");
    await assertSheetCollapsed(assert);
    await waitForSheetUnmount();

    assert.dom(".d-stack__view").doesNotExist("Escape closes the stack");
  });

  test("@onClosed is called when sheet closes", async function (assert) {
    await renderSheet(DStack, { onClosed: () => assert.step("closed") });

    await click(".open-sheet");
    await waitForSheetOpen();
    await click(".dismiss-sheet");
    await assertSheetCollapsed(assert);

    assert.verifySteps([], "the callback waits until unmount is safe");

    await waitForSheetUnmount();

    assert.verifySteps(["closed"], "the stack calls @onClosed once");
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
    await openParentStack();

    assert
      .dom(".d-stack__view")
      .exists({ count: 1 }, "only the parent is open");

    await click(".open-nested");
    await waitFor(".close-nested");

    assert
      .dom(".d-stack__view")
      .exists({ count: 2 }, "both stacks are mounted");
  });

  test("nested stack registers its component ID", async function (assert) {
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");
    await openParentStack({
      componentId: "registered-parent-stack",
      defaultPresented: true,
    });

    const controlledSheetId =
      find(".open-nested").getAttribute("aria-controls");
    const nestedRegistration = [...sheetLayerStore.rootsByComponentId].find(
      ([componentId, root]) =>
        componentId !== "registered-parent-stack" &&
        root.sheet.id === controlledSheetId
    );

    assert.notStrictEqual(
      nestedRegistration,
      undefined,
      "the nested trigger resolves a registered root"
    );

    const [componentId, nestedRoot] = nestedRegistration;
    const previousController = nestedRoot.sheet;

    assert.strictEqual(
      sheetLayerStore.getRootByComponentId(componentId),
      nestedRoot,
      "the nested component ID resolves through sheet-layer-store"
    );

    await click(".open-nested");
    await waitForSheetOpen({ count: 2 });
    await click(".close-nested");
    await waitFor(".d-stack__view", { count: 1, timeout: 5000 });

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
    const { parentView, parentContent } = await openParentStack();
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

    let failedFrame;
    let nestedWasVisible = false;
    let monitorFrame;
    const checkFrame = () => {
      const parent = stackFrame(parentView, parentContent);
      if (!parent.visible || !parentScrollContainer.isConnected) {
        failedFrame = { parent, scrollLeft: parentScrollContainer.scrollLeft };
        return;
      }

      const nestedView = findAll(".d-stack__view")[1];
      const nestedContent = nestedView?.querySelector(".d-stack__content");
      if (nestedContent) {
        const nested = stackFrame(nestedView, nestedContent);
        if (nestedWasVisible && !nested.visible) {
          failedFrame = { nested };
          return;
        }
        nestedWasVisible ||= nested.visible;
      }

      monitorFrame = requestAnimationFrame(checkFrame);
    };

    monitorFrame = requestAnimationFrame(checkFrame);
    try {
      await click(".open-nested");
      await waitFor(".close-nested");
      await waitForSheetOpen({ count: 2 });
    } finally {
      cancelAnimationFrame(monitorFrame);
    }

    assert.strictEqual(
      failedFrame,
      undefined,
      "neither stack disappears during nested opening"
    );
    assert.false(
      parentView.matches("[data-d-sheet~='closed']"),
      "the parent remains open after nested presentation"
    );
    assert.dom(".d-stack__view").exists({ count: 2 }, "both stacks are open");

    const nestedView = find(".close-nested").closest(".d-stack__view");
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

    await waitFor(".d-stack__view", { count: 1, timeout: 5000 });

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
    const initialRegistration = registeredStack.stackingAnimations[0];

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
      registeredStack.stackingAnimations.length,
      1,
      "the outlet keeps one animation registration"
    );
    assert.strictEqual(
      registeredStack.stackingAnimations[0],
      initialRegistration,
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
        { overflowY: "hidden" },
        "the scroll port is disabled during stack animation"
      )
      .hasStyle(
        { overflowAnchor: "none" },
        "the scroll port does not anchor during stack animation"
      )
      .hasStyle(
        { paddingRight: "13px" },
        "the hidden vertical scrollbar keeps its layout space"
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
    const initialRegistration = sheet.stackingAnimations[0];

    assert.true(
      "translateY" in initialRegistration.config,
      "the initial mobile animation follows the vertical track"
    );

    renderVersion.value++;
    await rerender();

    assert.strictEqual(
      sheet.stackingAnimations[0],
      initialRegistration,
      "an unrelated render keeps the animation registration"
    );
    assert.strictEqual(
      sheet.stackingAnimations.length,
      1,
      "an unrelated render keeps exactly one animation registration"
    );

    stackMediaQuery.matches = true;
    stackMediaQuery.dispatchEvent(new Event("change"));
    await rerender();

    assert.strictEqual(
      sheet.stackingAnimations.length,
      1,
      "a track change still leaves one animation registration"
    );
    assert.notStrictEqual(
      sheet.stackingAnimations[0],
      initialRegistration,
      "a track change replaces the cached animation registration"
    );
    assert.true(
      "translateX" in sheet.stackingAnimations[0].config,
      "the replacement animation follows the horizontal track"
    );
  });
});
