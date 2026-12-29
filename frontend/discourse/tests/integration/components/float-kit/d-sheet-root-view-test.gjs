import { tracked } from "@glimmer/tracking";
import {
  clearRender,
  find,
  focus,
  render,
  settled,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { isInsidePreventionContainer } from "discourse/float-kit/components/d-scroll/focus-scroll-utils";
import DSheet from "discourse/float-kit/components/d-sheet";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  setupSheetLayout,
  SHORT_SHEET_ANIMATION,
  waitForSheetOpen,
} from "discourse/tests/helpers/d-sheet-helper";

const SKIPPED_ANIMATION_SETTINGS = { skip: true };

async function renderStackedSheet(
  owner,
  { defaultPresented, shouldRenderView, exitingAnimationSettings }
) {
  const stackId = tracked("dynamic-stack-a");
  const sheetLayerStore = owner.lookup("service:sheet-layer-store");
  const sheetStackRegistry = owner.lookup("service:sheet-stack-registry");

  await render(
    <template>
      <DSheet.Stack.Root @componentId="dynamic-stack-a" />
      <DSheet.Stack.Root @componentId="dynamic-stack-b" />
      <DSheet.Root
        @componentId="dynamic-stack-sheet"
        @defaultPresented={{defaultPresented}}
        @forComponent={{stackId.value}}
        as |sheet|
      >
        <DSheet.View
          @enteringAnimationSettings={{SKIPPED_ANIMATION_SETTINGS}}
          @exitingAnimationSettings={{exitingAnimationSettings}}
          @sheet={{sheet}}
          @shouldRenderView={{shouldRenderView}}
          @swipe={{false}}
          as |view|
        >
          <view.Content as |ContentTag|>
            <ContentTag>Content</ContentTag>
          </view.Content>
        </DSheet.View>
      </DSheet.Root>
    </template>
  );

  const root = sheetLayerStore.getRootByComponentId("dynamic-stack-sheet");
  return { root, stackId, sheetStackRegistry };
}

async function renderClosingSheet(owner) {
  const stack = await renderStackedSheet(owner, {
    defaultPresented: true,
    exitingAnimationSettings: { duration: 200, easing: "linear" },
  });
  const { root } = stack;
  await waitForSheetOpen();

  root.dismiss();
  await waitUntil(() => root.sheet.isClosing, {
    timeoutMessage: "the first sheet begins closing",
  });
  return stack;
}

module(
  "Integration | Component | FloatKit | DSheet | Root and View",
  function (hooks) {
    setupRenderingTest(hooks);
    setupSheetLayout(hooks);
    hooks.afterEach(() => sinon.restore());

    test("Root updates its component registration when componentId changes", async function (assert) {
      const componentId = tracked("first-sheet");
      const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");

      await render(
        <template><DSheet.Root @componentId={{componentId.value}} /></template>
      );

      const root = sheetLayerStore.getRootByComponentId("first-sheet");
      assert.notStrictEqual(
        root,
        undefined,
        "the initial component ID resolves to the Root"
      );

      componentId.value = "second-sheet";
      await settled();

      assert.strictEqual(
        sheetLayerStore.getRootByComponentId("first-sheet"),
        undefined,
        "the previous component ID is released"
      );
      assert.strictEqual(
        sheetLayerStore.getRootByComponentId("second-sheet"),
        root,
        "the new component ID resolves to the same Root"
      );

      await clearRender();

      assert.strictEqual(
        sheetLayerStore.getRootByComponentId("second-sheet"),
        undefined,
        "the current component ID is released on destruction"
      );
    });

    test("Root reparents an open sheet when forComponent changes", async function (assert) {
      const { root, stackId, sheetStackRegistry } = await renderStackedSheet(
        this.owner,
        { defaultPresented: true, shouldRenderView: true }
      );
      await waitUntil(() => root.sheet.isOpen && root.sheet.staging === "none");

      const controller = root.sheet;
      const sheetId = controller.id;

      assert.true(
        sheetStackRegistry.sheetsFor("dynamic-stack-a").includes(controller),
        "the open sheet starts in the source stack"
      );

      stackId.value = "dynamic-stack-b";
      await settled();

      assert.strictEqual(
        root.sheet,
        controller,
        "reparenting preserves the live controller"
      );
      assert.strictEqual(root.sheet.id, sheetId, "the sheet ID remains stable");
      assert.false(
        sheetStackRegistry.sheetsFor("dynamic-stack-a").includes(controller),
        "the source stack releases the controller"
      );
      assert.strictEqual(
        sheetStackRegistry.getTopmostSheetInStack("dynamic-stack-b"),
        controller,
        "the target stack receives the same controller once"
      );
      assert.strictEqual(
        sheetStackRegistry.sheetsFor("dynamic-stack-b").length,
        1,
        "the target stack contains no duplicate registration"
      );

      stackId.value = null;
      await settled();

      assert.strictEqual(
        root.sheet,
        controller,
        "detaching preserves the open sheet"
      );
      assert.true(controller.isOpen, "detaching does not dismiss the sheet");
      assert.strictEqual(
        controller.stackId,
        null,
        "the sheet has no parent stack"
      );
      assert.false(
        sheetStackRegistry.hasMountedSheets("dynamic-stack-b"),
        "the stack releases the detached sheet"
      );
    });

    test("a pending open follows the latest forComponent target", async function (assert) {
      const { root, stackId, sheetStackRegistry } = await renderStackedSheet(
        this.owner,
        { shouldRenderView: true }
      );
      const parentA = { phase: "opening" };
      const parentB = { phase: "opening" };
      sheetStackRegistry.registerSheetWithStack("dynamic-stack-a", parentA);
      sheetStackRegistry.registerSheetWithStack("dynamic-stack-b", parentB);
      sheetStackRegistry.activate(parentA);
      sheetStackRegistry.activate(parentB);

      root.present();
      await settled();
      assert.false(
        root.sheet.isPresented,
        "opening waits for the source stack to settle"
      );

      stackId.value = "dynamic-stack-b";
      await settled();
      sheetStackRegistry.unregisterSheetFromStack(parentA);
      await settled();

      assert.false(
        root.sheet.isPresented,
        "releasing the old parent leaves the target wait intact"
      );
      assert.deepEqual(
        sheetStackRegistry.sheetsFor("dynamic-stack-a"),
        [],
        "the waiting sheet cannot open in the old stack"
      );

      sheetStackRegistry.unregisterSheetFromStack(parentB);
      await waitUntil(() => root.sheet.isOpen);

      assert.strictEqual(
        sheetStackRegistry.getTopmostSheetInStack("dynamic-stack-b"),
        root.sheet,
        "the sheet opens in the latest target stack"
      );
    });

    test("presenting during exit reopens the same sheet without waiting for unmount", async function (assert) {
      const { root, sheetStackRegistry } = await renderClosingSheet(this.owner);
      const controller = root.sheet;

      root.present();
      await waitUntil(() => root.sheet.isOpen, {
        timeout: 2000,
        timeoutMessage: "the sheet reopens before the retention period expires",
      });

      assert.strictEqual(
        root.sheet,
        controller,
        "the sheet reuses its controller"
      );
      assert.strictEqual(
        sheetStackRegistry.getTopmostSheetInStack("dynamic-stack-a"),
        controller,
        "the reopened sheet returns to the front of the stack"
      );
      assert.strictEqual(
        sheetStackRegistry.sheetsFor("dynamic-stack-a").length,
        1,
        "reopening registers the sheet only once"
      );
    });

    test("a queued reopen survives expiry of the retained view", async function (assert) {
      const { root, sheetStackRegistry, stackId } = await renderClosingSheet(
        this.owner
      );
      const dismissed = root.sheet;
      await waitUntil(() => dismissed.isClosedPending);

      const parent = { phase: "opening" };
      sheetStackRegistry.registerSheetWithStack(stackId.value, parent);
      sheetStackRegistry.activate(parent);
      root.present();
      await settled();

      dismissed.unmount();
      await settled();
      assert.notStrictEqual(root.sheet, dismissed, "the old view expired");
      assert.true(
        root.effectivePresented,
        "the pending request still belongs to the root"
      );
      assert.false(
        root.sheet.isPresented,
        "the opening still waits for the parent"
      );

      sheetStackRegistry.unregisterSheetFromStack(parent);
      await waitUntil(() => root.sheet.isOpen);
      assert.strictEqual(
        sheetStackRegistry.getTopmostSheetInStack(stackId.value),
        root.sheet
      );
    });

    test("a closing sheet defers a new stack target to its replacement", async function (assert) {
      const { root, stackId, sheetStackRegistry } = await renderClosingSheet(
        this.owner
      );
      const closingController = root.sheet;
      const sheetId = closingController.id;

      stackId.value = "dynamic-stack-b";
      await settled();

      assert.true(
        sheetStackRegistry
          .sheetsFor("dynamic-stack-a")
          .includes(closingController),
        "the closing controller remains owned by its source stack"
      );

      root.present();
      await waitUntil(() => root.sheet.isOpen, {
        timeout: 2000,
        timeoutMessage: "the replacement opens in its target stack",
      });

      assert.notStrictEqual(
        root.sheet,
        closingController,
        "the reopen uses a replacement controller"
      );
      assert.strictEqual(root.sheet.id, sheetId, "the Root keeps its sheet ID");
      assert.false(
        sheetStackRegistry.hasMountedSheets("dynamic-stack-a"),
        "the source stack releases the old controller and its outlet styles"
      );
      assert.strictEqual(
        sheetStackRegistry.getTopmostSheetInStack("dynamic-stack-b"),
        root.sheet,
        "the replacement opens in the latest target stack"
      );

      closingController.requestDismiss();
      assert.true(
        root.effectivePresented,
        "a late dismissal from the old controller cannot close the replacement"
      );
    });

    test("an open no-op does not queue a later reopen", async function (assert) {
      const presented = tracked(false);
      const dismissalPhases = [];
      let root;
      const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");
      const onPresentedChange = (value) => {
        presented.value = value;
      };
      const onActiveDetentChange = (detent) => {
        if (detent === 1) {
          dismissalPhases.push(root.sheet.phase);
          presented.value = false;
        }
      };

      await render(
        <template>
          <DSheet.Root
            @componentId="opening-presentation-sheet"
            @onActiveDetentChange={{onActiveDetentChange}}
            @onPresentedChange={{onPresentedChange}}
            @presented={{presented.value}}
            as |sheet|
          >
            <DSheet.Portal @sheet={{sheet}}>
              <DSheet.View
                @enteringAnimationSettings={{SHORT_SHEET_ANIMATION}}
                @exitingAnimationSettings={{SHORT_SHEET_ANIMATION}}
                @sheet={{sheet}}
                @swipe={{false}}
              >
                <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                  <ContentTag>Content</ContentTag>
                </DSheet.Content>
              </DSheet.View>
            </DSheet.Portal>
          </DSheet.Root>
        </template>
      );

      root = sheetLayerStore.getRootByComponentId("opening-presentation-sheet");

      presented.value = true;
      await waitUntil(
        () => root.sheet.isOpen && root.sheet.staging === "none",
        { timeoutMessage: "the close request during entry is ignored" }
      );
      await settled();

      assert.deepEqual(
        dismissalPhases,
        ["opening"],
        "dismissal is requested once during entry"
      );
      assert.false(
        presented.value,
        "the ignored close leaves controlled presentation dismissed"
      );

      presented.value = true;
      await settled();

      const openController = root.sheet;
      presented.value = false;
      await waitUntil(() => openController.isClosedPending, {
        timeoutMessage: "the later dismissal completes before unmount",
      });
      openController.unmount();
      await settled();

      assert.notStrictEqual(
        root.sheet,
        openController,
        "the completed close installs a fresh controller"
      );
      assert.strictEqual(
        root.sheet.staging,
        "none",
        "the prior no-op open does not reopen the replacement"
      );
      assert.true(
        root.sheet.safeToUnmount,
        "the replacement stays closed after presentation becomes false"
      );
    });

    test("Root keeps one sheet ID across controller lifecycles", async function (assert) {
      const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");

      await render(
        <template>
          <DSheet.Root @componentId="stable-sheet" as |sheet|>
            <DSheet.Trigger
              class="stable-sheet-trigger"
              @forComponent="stable-sheet"
            >
              Open
            </DSheet.Trigger>
            <DSheet.View
              class="stable-sheet-view"
              @sheet={{sheet}}
              @shouldRenderView={{true}}
            />
          </DSheet.Root>
        </template>
      );

      const root = sheetLayerStore.getRootByComponentId("stable-sheet");
      const firstController = root.sheet;
      const sheetId = firstController.id;

      assert
        .dom(".stable-sheet-view")
        .doesNotHaveAttribute(
          "aria-modal",
          "a force-rendered closed view is not exposed as modal"
        );

      root.handleSheetClosed();
      await settled();

      assert.notStrictEqual(
        root.sheet,
        firstController,
        "a closed lifecycle still receives a fresh controller"
      );
      assert.strictEqual(
        root.sheet.id,
        sheetId,
        "the Root-owned sheet ID remains stable"
      );
      assert.dom(".stable-sheet-view").hasAttribute("id", sheetId);
      assert
        .dom(".stable-sheet-trigger")
        .hasAttribute(
          "aria-controls",
          sheetId,
          "external trigger relationships survive close and reopen"
        );
    });

    test("View protects its sheet-owned identity and focus attributes", async function (assert) {
      const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");

      await render(
        <template>
          <DSheet.Root
            @componentId="protected-view-attributes"
            @sheetRole="dialog"
            as |sheet|
          >
            <DSheet.View
              aria-describedby="consumer-description"
              aria-labelledby="consumer-label"
              class="protected-attributes-view"
              id="consumer-view-id"
              role="alertdialog"
              tabindex="0"
              @sheet={{sheet}}
              @shouldRenderView={{true}}
            />
          </DSheet.Root>
        </template>
      );

      const { sheet } = sheetLayerStore.getRootByComponentId(
        "protected-view-attributes"
      );

      assert
        .dom(".protected-attributes-view")
        .hasAttribute("id", sheet.id, "the sheet ID cannot be replaced");
      assert
        .dom(".protected-attributes-view")
        .hasAttribute("role", "dialog", "the Root owns the sheet role");
      assert
        .dom(".protected-attributes-view")
        .hasAttribute("tabindex", "-1", "the View remains a focus fallback");
      assert
        .dom(".protected-attributes-view")
        .hasAttribute(
          "aria-labelledby",
          "consumer-label",
          "the consumer can replace the default label relationship"
        );
      assert
        .dom(".protected-attributes-view")
        .hasAttribute(
          "aria-describedby",
          "consumer-description",
          "the consumer can replace the default description relationship"
        );
    });

    test("Root gives sheetRole precedence over its role alias without an implicit role", async function (assert) {
      const role = tracked(undefined);
      const sheetRole = tracked(undefined);
      await render(
        <template>
          <DSheet.Root
            @role={{role.value}}
            @sheetRole={{sheetRole.value}}
            as |sheet|
          >
            <DSheet.View
              class="primitive-view"
              @sheet={{sheet}}
              @shouldRenderView={{true}}
            />
          </DSheet.Root>
        </template>
      );

      const view = find(".primitive-view");
      assert.dom(view).doesNotHaveAttribute("role");

      role.value = "alertdialog";
      await settled();
      assert.dom(view).hasAttribute("role", "alertdialog");

      sheetRole.value = "dialog";
      await settled();
      assert.dom(view).hasAttribute("role", "dialog");

      sheetRole.value = undefined;
      await settled();
      assert.dom(view).hasAttribute("role", "alertdialog");
    });

    test("View retains its focus outline as the fallback target", async function (assert) {
      await render(
        <template>
          <DSheet.Root @inertOutside={{false}} as |sheet|>
            <DSheet.View
              class="fallback-focus-view"
              @sheet={{sheet}}
              @shouldRenderView={{true}}
            />
          </DSheet.Root>
        </template>
      );

      await focus(".fallback-focus-view");

      const view = find(".fallback-focus-view");
      assert.dom(view).isFocused("the View can receive fallback focus");
      assert.notStrictEqual(
        getComputedStyle(view).outlineStyle,
        "none",
        "the user-agent focus outline remains visible"
      );
    });

    test("View configures only when its configuration or Controller changes", async function (assert) {
      const initialConfigureTiming = [];
      const firstConfigure = sinon.spy(() => {
        initialConfigureTiming.push(
          document.querySelector(".configuration-identity-view") !== null
        );
      });
      const replacementConfigure = sinon.spy();
      const createController = (id, configure) => ({
        configure,
        effectiveSwipeTrapClass: null,
        handleFocus() {},
        id,
        inertOutside: true,
        isScrollTrapActive: false,
        isStackAnimating: false,
        nativeFocusScrollPrevention: false,
        primaryScrollTrapAxisClass: "scroll-vertical",
        registerView() {},
        role: "dialog",
        scrollContainerShouldBePassThrough: false,
        isClosed: false,
        staging: "none",
        tracks: "bottom",
        unregisterView() {},
      });
      const firstController = createController("first-sheet", firstConfigure);
      const replacementController = createController(
        "replacement-sheet",
        replacementConfigure
      );
      const controller = tracked(firstController);
      const marker = tracked("initial");
      const tracks = tracked("bottom");

      await render(
        <template>
          <DSheet.View
            class="configuration-identity-view"
            data-marker={{marker.value}}
            @inertOutside={{true}}
            @sheet={{controller.value}}
            @shouldRenderView={{true}}
            @tracks={{tracks.value}}
          />
        </template>
      );

      assert.strictEqual(
        firstConfigure.callCount,
        1,
        "constructor and initial modifier setup share one configuration"
      );
      assert.deepEqual(
        initialConfigureTiming,
        [false],
        "the initial configuration is applied before the View renders"
      );

      marker.value = "updated";
      await settled();

      assert
        .dom(".configuration-identity-view")
        .hasAttribute(
          "data-marker",
          "updated",
          "the unrelated render completes"
        );
      assert.strictEqual(
        firstConfigure.callCount,
        1,
        "an unrelated render does not reconfigure the sheet"
      );

      tracks.value = "top";
      await settled();

      assert.strictEqual(
        firstConfigure.callCount,
        2,
        "a configuration argument change configures once"
      );
      assert.strictEqual(
        firstConfigure.lastCall.args[0].tracks,
        "top",
        "the changed configuration is forwarded"
      );

      controller.value = replacementController;
      await settled();

      assert.strictEqual(
        firstConfigure.callCount,
        2,
        "the previous Controller is not configured again"
      );
      assert.strictEqual(
        replacementConfigure.callCount,
        1,
        "a replacement Controller receives the current configuration once"
      );
      assert.strictEqual(
        replacementConfigure.firstCall.args[0].tracks,
        "top",
        "the replacement receives the latest configuration"
      );
    });

    test("hidden View configures a replacement Controller before reopening", async function (assert) {
      const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");

      await render(
        <template>
          <DSheet.Root @componentId="hidden-view-configuration" as |sheet|>
            <DSheet.View
              @enteringAnimationSettings={{SKIPPED_ANIMATION_SETTINGS}}
              @sheet={{sheet}}
              @tracks="right"
            />
          </DSheet.Root>
        </template>
      );

      const root = sheetLayerStore.getRootByComponentId(
        "hidden-view-configuration"
      );
      const firstController = root.sheet;

      root.handleSheetClosed();
      await settled();

      assert.notStrictEqual(
        root.sheet,
        firstController,
        "the closed lifecycle creates a replacement Controller"
      );
      assert.strictEqual(
        root.sheet.tracks,
        "right",
        "the hidden View configures the replacement track"
      );
      root.present();
      root.openSheet();

      assert.strictEqual(
        root.sheet.staging,
        "open",
        "the second open uses the configured skipped-opening path"
      );
    });

    test("View inherits changes to Root inertOutside unless it has an override", async function (assert) {
      const rootInert = tracked(true);
      const viewInert = tracked(undefined);

      await render(
        <template>
          <button class="background" type="button">Background</button>
          <DSheet.Root
            @defaultPresented={{true}}
            @inertOutside={{rootInert.value}}
            as |sheet|
          >
            <DSheet.View
              @enteringAnimationSettings={{SKIPPED_ANIMATION_SETTINGS}}
              @inertOutside={{viewInert.value}}
              @sheet={{sheet}}
              as |view|
            >
              <view.Content as |ContentTag|>
                <ContentTag>Content</ContentTag>
              </view.Content>
            </DSheet.View>
          </DSheet.Root>
        </template>
      );
      await waitForSheetOpen();

      const view = find("[data-d-sheet~='view']");
      const background = find(".background");
      assert.dom(view).hasAttribute("aria-modal", "true");
      assert.true(
        background.inert,
        "the sheet initially blocks the background"
      );

      rootInert.value = false;
      await settled();
      assert.dom(view).doesNotHaveAttribute("aria-modal");
      assert.dom(view).hasAttribute("data-d-sheet", /no-pointer-events/);
      assert.false(background.inert, "the View follows the Root");

      viewInert.value = true;
      rootInert.value = true;
      await settled();
      rootInert.value = false;
      await settled();

      assert.dom(view).hasAttribute("aria-modal", "true");
      assert.false(view.matches("[data-d-sheet~='no-pointer-events']"));
      assert.true(background.inert, "the View override wins");

      viewInert.value = undefined;
      await settled();
      assert.false(background.inert, "inheritance resumes");
    });

    test("View applies native focus scroll prevention dynamically", async function (assert) {
      const nativeFocusScrollPrevention = tracked(undefined);

      await render(
        <template>
          <DSheet.Root as |sheet|>
            <DSheet.View
              @nativeFocusScrollPrevention={{nativeFocusScrollPrevention.value}}
              @sheet={{sheet}}
              @shouldRenderView={{true}}
            >
              <input aria-label="Focus target" class="sheet-focus-target" />
            </DSheet.View>
          </DSheet.Root>
        </template>
      );

      const viewSelector = "[data-d-sheet~='view']";

      assert
        .dom(viewSelector)
        .hasAttribute(
          "data-d-scroll-focus-prevention",
          "true",
          "focus scroll prevention is enabled by default"
        );
      assert.true(
        isInsidePreventionContainer(find(".sheet-focus-target")),
        "focus targets resolve the sheet view as their prevention container"
      );

      nativeFocusScrollPrevention.value = false;
      await settled();

      assert
        .dom(viewSelector)
        .doesNotHaveAttribute(
          "data-d-scroll-focus-prevention",
          "disabling prevention removes the marker"
        );
      assert.false(
        isInsidePreventionContainer(find(".sheet-focus-target")),
        "focus targets stop resolving to an enabled prevention container"
      );

      nativeFocusScrollPrevention.value = true;
      await settled();

      assert
        .dom(viewSelector)
        .hasAttribute(
          "data-d-scroll-focus-prevention",
          "true",
          "re-enabling prevention restores the marker"
        );

      await clearRender();

      assert
        .dom("[data-d-scroll-focus-prevention='true']")
        .doesNotExist("the prevention marker is cleaned up with the view");
    });

    test("View forwards onFocusInside across its focus scope", async function (assert) {
      const focusEvents = [];
      const onFocusInside = (event) => {
        event.changeDefault({ handled: true });
        focusEvents.push(event);
      };

      await render(
        <template>
          <DSheet.Root as |sheet|>
            <DSheet.View
              @onFocusInside={{onFocusInside}}
              @sheet={{sheet}}
              @shouldRenderView={{true}}
            >
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <button class="focus-inside" type="button">Focus me</button>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Root>
        </template>
      );

      await focus("[data-d-sheet~='view']");
      await focus(".focus-inside");

      assert.strictEqual(
        focusEvents.length,
        2,
        "the callback runs across the entire View"
      );
      assert.strictEqual(
        focusEvents[0].nativeEvent.target,
        find("[data-d-sheet~='view']"),
        "the callback receives focus on the View outside its scroll container"
      );
      assert.strictEqual(
        focusEvents[1].nativeEvent.target,
        find(".focus-inside"),
        "the callback receives the native focus event"
      );
      assert.true(
        focusEvents.every((event) => event.handled),
        "changeDefault updates each behavior event"
      );
    });
  }
);
