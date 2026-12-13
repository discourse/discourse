import { tracked } from "@glimmer/tracking";
import { trackedObject } from "@ember/reactive/collections";
import { trustHTML } from "@ember/template";
import {
  clearRender,
  find,
  findAll,
  focus,
  render,
  settled,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { isInsidePreventionContainer } from "discourse/float-kit/components/d-scroll/focus-scroll-utils";
import DSheet from "discourse/float-kit/components/d-sheet";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const SKIPPED_ANIMATION_SETTINGS = { skip: true };
const ANIMATED_ANIMATION_SETTINGS = { skip: false };

function createBackdropSheet(overrides = {}) {
  return {
    isStackAnimating: false,
    registerBackdrop() {},
    registerTravelAnimation() {
      return () => {};
    },
    unregisterBackdrop() {},
    ...overrides,
  };
}

async function renderClosingSheet(owner) {
  const stackId = tracked("closing-stack-a");
  const exiting = { duration: 200, easing: "linear" };
  const sheetLayerStore = owner.lookup("service:sheet-layer-store");
  const sheetStackRegistry = owner.lookup("service:sheet-stack-registry");

  await render(
    <template>
      <DSheet.Stack.Root @componentId="closing-stack-a" />
      <DSheet.Stack.Root @componentId="closing-stack-b" />
      <DSheet.Root
        @componentId="closing-stack-sheet"
        @defaultPresented={{true}}
        @forComponent={{stackId.value}}
        as |sheet|
      >
        <DSheet.View
          @enteringAnimationSettings={{SKIPPED_ANIMATION_SETTINGS}}
          @exitingAnimationSettings={{exiting}}
          @sheet={{sheet}}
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

  const root = sheetLayerStore.getRootByComponentId("closing-stack-sheet");
  await waitUntil(() => root.sheet.isOpen && root.sheet.staging === "none");

  root.dismiss();
  await waitUntil(() => root.sheet.isClosing, {
    timeoutMessage: "the first sheet begins closing",
  });
  return { root, stackId, sheetStackRegistry };
}

module("Integration | Component | FloatKit | DSheet", function (hooks) {
  setupRenderingTest(hooks);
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
    const stackId = tracked("dynamic-stack-a");
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");
    const sheetStackRegistry = this.owner.lookup(
      "service:sheet-stack-registry"
    );

    await render(
      <template>
        <DSheet.Stack.Root @componentId="dynamic-stack-a" />
        <DSheet.Stack.Root @componentId="dynamic-stack-b" />
        <DSheet.Root
          @componentId="dynamic-stack-sheet"
          @defaultPresented={{true}}
          @forComponent={{stackId.value}}
          as |sheet|
        >
          <DSheet.View
            @enteringAnimationSettings={{SKIPPED_ANIMATION_SETTINGS}}
            @sheet={{sheet}}
            @shouldRenderView={{true}}
            @swipe={{false}}
            as |view|
          >
            <view.Content>Content</view.Content>
          </DSheet.View>
        </DSheet.Root>
      </template>
    );

    const root = sheetLayerStore.getRootByComponentId("dynamic-stack-sheet");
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
    const targetStackId = tracked("pending-stack-a");
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");
    const sheetStackRegistry = this.owner.lookup(
      "service:sheet-stack-registry"
    );
    await render(
      <template>
        <DSheet.Stack.Root @componentId="pending-stack-a" />
        <DSheet.Stack.Root @componentId="pending-stack-b" />
        <DSheet.Root
          @componentId="pending-stack-sheet"
          @forComponent={{targetStackId.value}}
          as |sheet|
        >
          <DSheet.View
            @enteringAnimationSettings={{SKIPPED_ANIMATION_SETTINGS}}
            @sheet={{sheet}}
            @shouldRenderView={{true}}
            @swipe={{false}}
            as |view|
          >
            <view.Content>Content</view.Content>
          </DSheet.View>
        </DSheet.Root>
      </template>
    );

    const root = sheetLayerStore.getRootByComponentId("pending-stack-sheet");
    const parentA = { phase: "opening" };
    const parentB = { phase: "opening" };
    sheetStackRegistry.registerSheetWithStack("pending-stack-a", parentA);
    sheetStackRegistry.registerSheetWithStack("pending-stack-b", parentB);
    sheetStackRegistry.activate(parentA);
    sheetStackRegistry.activate(parentB);

    root.present();
    await settled();
    assert.false(
      root.sheet.isPresented,
      "opening waits for the source stack to settle"
    );

    targetStackId.value = "pending-stack-b";
    await settled();
    sheetStackRegistry.unregisterSheetFromStack(parentA);
    await settled();

    assert.false(
      root.sheet.isPresented,
      "releasing the old parent leaves the target wait intact"
    );
    assert.deepEqual(
      sheetStackRegistry.sheetsFor("pending-stack-a"),
      [],
      "the waiting sheet cannot open in the old stack"
    );

    sheetStackRegistry.unregisterSheetFromStack(parentB);
    await waitUntil(() => root.sheet.isOpen);

    assert.strictEqual(
      sheetStackRegistry.getTopmostSheetInStack("pending-stack-b"),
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
      sheetStackRegistry.getTopmostSheetInStack("closing-stack-a"),
      controller,
      "the reopened sheet returns to the front of the stack"
    );
    assert.strictEqual(
      sheetStackRegistry.sheetsFor("closing-stack-a").length,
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

    stackId.value = "closing-stack-b";
    await settled();

    assert.true(
      sheetStackRegistry
        .sheetsFor("closing-stack-a")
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
      sheetStackRegistry.hasMountedSheets("closing-stack-a"),
      "the source stack releases the old controller and its outlet styles"
    );
    assert.strictEqual(
      sheetStackRegistry.getTopmostSheetInStack("closing-stack-b"),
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
    const openingFrames = [];
    let root;
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");
    const onPresentedChange = (value) => {
      presented.value = value;
    };
    const onTravel = () => {
      if (!root?.sheet.isOpening) {
        return;
      }

      openingFrames.push(true);
      if (openingFrames.length === 3) {
        presented.value = false;
      }
    };

    await render(
      <template>
        <DSheet.Root
          @componentId="opening-presentation-sheet"
          @onPresentedChange={{onPresentedChange}}
          @presented={{presented.value}}
          as |sheet|
        >
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View
              @enteringAnimationSettings={{ANIMATED_ANIMATION_SETTINGS}}
              @onTravel={{onTravel}}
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
    await waitUntil(() => openingFrames.length >= 3);
    await settled();
    await waitUntil(() => root.sheet.isOpen && root.sheet.staging === "none");

    assert.false(
      presented.value,
      "the ignored close leaves controlled presentation dismissed"
    );

    presented.value = true;
    await settled();

    const openController = root.sheet;
    presented.value = false;
    await waitUntil(() => openController.isClosedPending);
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

  test("Trigger exposes its structural touch-target tokens", async function (assert) {
    const sheet = {
      id: "sheet-id",
      isPresented: false,
      role: "dialog",
    };

    await render(
      <template>
        <DSheet.Trigger data-d-sheet="consumer-trigger-token" @sheet={{sheet}}>
          Open
        </DSheet.Trigger>
      </template>
    );

    assert
      .dom("[data-d-sheet~='trigger']")
      .exists("the trigger exposes its structural token");
    assert
      .dom("[data-d-sheet~='touch-target-expander']")
      .exists("the trigger opts into the expanded touch target");
    assert
      .dom("[data-d-sheet~='consumer-trigger-token']")
      .exists("the trigger preserves consumer tokens");
    assert
      .dom("[data-d-sheet~='trigger']")
      .hasAttribute(
        "aria-expanded",
        "false",
        "the present trigger exposes presentation state"
      );
  });

  test("Root and action primitives retain Outlet behavior", async function (assert) {
    const animation = { opacity: [0, 1] };
    const registrations = [];
    const sheet = {
      detents: ["50vh", "100vh"],
      id: "action-sheet-id",
      isPresented: false,
      isStackAnimating: false,
      registerTravelAnimation(options) {
        registrations.push(options);
        return () => {};
      },
      role: "dialog",
    };

    await render(
      <template>
        <DSheet.Root class="root-outlet" @travelAnimation={{animation}}>
          <DSheet.Trigger
            class="trigger-outlet"
            @sheet={{sheet}}
            @travelAnimation={{animation}}
          >
            Open
          </DSheet.Trigger>
          <DSheet.Handle
            class="handle-outlet"
            @sheet={{sheet}}
            @travelAnimation={{animation}}
          />
        </DSheet.Root>
      </template>
    );

    assert
      .dom(".root-outlet[data-d-sheet~='root'][data-d-sheet~='outlet']")
      .exists("Root is an animation outlet");
    assert
      .dom(".trigger-outlet[data-d-sheet~='trigger'][data-d-sheet~='outlet']")
      .exists("Trigger is an animation outlet");
    assert
      .dom(".handle-outlet[data-d-sheet~='handle'][data-d-sheet~='outlet']")
      .exists("Handle inherits Trigger's animation outlet behavior");
    assert.deepEqual(
      registrations.map(({ target }) => target),
      [find(".trigger-outlet"), find(".handle-outlet")],
      "action animations register against their button elements"
    );
  });

  test("SpecialWrapper.Root defaults to a div", async function (assert) {
    const sheet = { tracks: "bottom" };

    await render(
      <template>
        <DSheet.SpecialWrapper.Root
          class="default-special-wrapper"
          @sheet={{sheet}}
        >
          Wrapped content
        </DSheet.SpecialWrapper.Root>
      </template>
    );

    assert
      .dom("div.default-special-wrapper")
      .hasText("Wrapped content", "the default element is a native div");
    assert
      .dom(".default-special-wrapper")
      .hasAttribute(
        "data-d-sheet",
        /special-wrapper-root/,
        "the default element receives the wrapper attributes"
      );
  });

  test("SpecialWrapper.Root preserves a contextual tag", async function (assert) {
    const sheet = { tracks: "bottom" };
    const SectionTag = <template>
      <section ...attributes>{{yield}}</section>
    </template>;

    await render(
      <template>
        <DSheet.SpecialWrapper.Root
          class="contextual-special-wrapper"
          @sheet={{sheet}}
          @tag={{SectionTag}}
        >
          Wrapped content
        </DSheet.SpecialWrapper.Root>
      </template>
    );

    assert
      .dom("section.contextual-special-wrapper")
      .hasText("Wrapped content", "the contextual element is rendered");
    assert
      .dom(".contextual-special-wrapper")
      .hasAttribute(
        "data-d-sheet",
        /special-wrapper-root/,
        "the contextual element receives the wrapper attributes"
      );
  });

  test("SpecialWrapper emits the ScrollTrap DOM contract", async function (assert) {
    const sheet = { tracks: "bottom" };

    await render(
      <template>
        <DSheet.SpecialWrapper.Root
          class="structural-special-wrapper"
          @sheet={{sheet}}
        >
          <DSheet.SpecialWrapper.Content class="special-wrapper-content">
            Wrapped content
          </DSheet.SpecialWrapper.Content>
        </DSheet.SpecialWrapper.Root>
      </template>
    );

    const wrapper = assert.dom(".structural-special-wrapper");

    wrapper.hasAttribute(
      "data-d-sheet",
      /scroll-trap-root/,
      "the wrapper is a scroll-trap root"
    );
    wrapper.hasAttribute(
      "data-d-sheet",
      /scroll-trap-marker/,
      "focus traversal can identify the trap boundary"
    );
    wrapper.hasAttribute(
      "data-d-sheet",
      /scroll-trap-end/,
      "the wrapper exposes the end-of-trap token"
    );
    wrapper.hasAttribute(
      "data-d-sheet",
      /scroll-horizontal/,
      "the trap axis is perpendicular to bottom-sheet travel"
    );
    assert
      .dom(".special-wrapper-content")
      .hasAttribute(
        "data-d-sheet",
        /scroll-trap-stabilizer/,
        "Content emits the stabilizer element"
      );
  });

  test("Content keeps detent markers keyed by index", async function (assert) {
    const detents = tracked(["20px", "40px"]);

    await render(
      <template>
        <DSheet.Root as |sheet|>
          <DSheet.View
            @detents={{detents.value}}
            @sheet={{sheet}}
            @shouldRenderView={{true}}
          >
            <DSheet.Content @sheet={{sheet}} />
          </DSheet.View>
        </DSheet.Root>
      </template>
    );

    const initialMarkers = findAll("[data-d-sheet~='detent-marker']");

    assert.strictEqual(
      initialMarkers.length,
      3,
      "configured detents and the full-content detent each receive a marker"
    );

    detents.value = ["40px", "20px"];
    await settled();

    const updatedMarkers = findAll("[data-d-sheet~='detent-marker']");

    assert.strictEqual(
      updatedMarkers[0],
      initialMarkers[0],
      "the first marker retains its index-owned element"
    );
    assert.strictEqual(
      updatedMarkers[1],
      initialMarkers[1],
      "the second marker retains its index-owned element"
    );
    assert.strictEqual(
      updatedMarkers[0].style.getPropertyValue("--d-sheet-marker-prev"),
      "0px",
      "the first marker has no previous detent"
    );
    assert.strictEqual(
      updatedMarkers[0].style.getPropertyValue("--d-sheet-marker-current"),
      "40px",
      "the first marker receives the updated current detent"
    );
    assert.strictEqual(
      updatedMarkers[1].style.getPropertyValue("--d-sheet-marker-prev"),
      "40px",
      "the second marker receives the updated previous detent"
    );
    assert.strictEqual(
      updatedMarkers[1].style.getPropertyValue("--d-sheet-marker-index"),
      "1",
      "the marker exposes its stable index"
    );
  });

  test("Root exposes sheetRole without an implicit role", async function (assert) {
    await render(
      <template>
        <DSheet.Root as |sheet|>
          <DSheet.View
            class="primitive-view"
            @sheet={{sheet}}
            @shouldRenderView={{true}}
          />
        </DSheet.Root>
      </template>
    );

    assert
      .dom(".primitive-view")
      .doesNotHaveAttribute("role", "the primitive has no default role");

    await clearRender();
    await render(
      <template>
        <DSheet.Root @sheetRole="dialog" as |sheet|>
          <DSheet.View
            class="primitive-view"
            @sheet={{sheet}}
            @shouldRenderView={{true}}
          />
        </DSheet.Root>
      </template>
    );

    assert
      .dom(".primitive-view")
      .hasAttribute("role", "dialog", "sheetRole configures the view role");

    await clearRender();
    await render(
      <template>
        <DSheet.Root @role="alertdialog" as |sheet|>
          <DSheet.View
            class="primitive-view"
            @sheet={{sheet}}
            @shouldRenderView={{true}}
          />
        </DSheet.Root>
      </template>
    );

    assert
      .dom(".primitive-view")
      .hasAttribute(
        "role",
        "alertdialog",
        "the previous role argument remains an alias"
      );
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
      .hasAttribute("data-marker", "updated", "the unrelated render completes");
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

  test("View inherits dynamic Root inertOutside configuration", async function (assert) {
    const inertOutside = tracked(true);
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");

    await render(
      <template>
        <DSheet.Root
          @componentId="inherited-inert-sheet"
          @inertOutside={{inertOutside.value}}
          as |sheet|
        >
          <DSheet.View
            class="inherited-inert-view"
            @sheet={{sheet}}
            @shouldRenderView={{true}}
          />
        </DSheet.Root>
      </template>
    );

    const { sheet } = sheetLayerStore.getRootByComponentId(
      "inherited-inert-sheet"
    );

    assert.true(sheet.inertOutside, "the initial Root option is inherited");

    inertOutside.value = false;
    await settled();

    assert.false(sheet.inertOutside, "the inherited option remains reactive");
    assert
      .dom(".inherited-inert-view")
      .hasAttribute(
        "data-d-sheet",
        /no-pointer-events/,
        "the View renders the updated inherited behavior"
      );
  });

  test("explicit View inertOutside outranks later Root changes", async function (assert) {
    const inertOutside = tracked(true);
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");

    await render(
      <template>
        <DSheet.Root
          @componentId="explicit-inert-sheet"
          @inertOutside={{inertOutside.value}}
          as |sheet|
        >
          <DSheet.View
            class="explicit-inert-view"
            @inertOutside={{true}}
            @sheet={{sheet}}
            @shouldRenderView={{true}}
          />
        </DSheet.Root>
      </template>
    );

    const { sheet } = sheetLayerStore.getRootByComponentId(
      "explicit-inert-sheet"
    );

    inertOutside.value = false;
    await settled();

    assert.true(
      sheet.inertOutside,
      "the unchanged explicit View option remains authoritative"
    );
    assert.false(
      find(".explicit-inert-view")
        .getAttribute("data-d-sheet")
        .split(" ")
        .includes("no-pointer-events"),
      "the explicit View behavior is preserved"
    );
  });

  test("sheet primitives preserve consumer data tokens", async function (assert) {
    await render(
      <template>
        <DSheet.Root
          data-d-sheet="consumer-root"
          @inertOutside={{false}}
          as |sheet|
        >
          <DSheet.View
            data-d-sheet="consumer-view"
            @sheet={{sheet}}
            @shouldRenderView={{true}}
          >
            <DSheet.Title data-d-sheet="consumer-title" @sheet={{sheet}}>
              Title
            </DSheet.Title>
            <DSheet.Description
              data-d-sheet="consumer-description"
              @sheet={{sheet}}
            >
              Description
            </DSheet.Description>
            <DSheet.Backdrop
              data-d-sheet="consumer-backdrop"
              @sheet={{sheet}}
            />
            <DSheet.BleedingBackground
              data-d-sheet="consumer-background"
              @sheet={{sheet}}
            />
          </DSheet.View>
        </DSheet.Root>
      </template>
    );

    for (const [consumerToken, structuralToken] of [
      ["consumer-root", "root"],
      ["consumer-view", "view"],
      ["consumer-title", "title"],
      ["consumer-description", "description"],
      ["consumer-backdrop", "backdrop"],
      ["consumer-background", "bleeding-background"],
    ]) {
      assert
        .dom(`[data-d-sheet~='${consumerToken}']`)
        .hasAttribute(
          "data-d-sheet",
          new RegExp(`(?:^|\\s)${structuralToken}(?:\\s|$)`),
          `${structuralToken} remains present with consumer tokens`
        );
    }

    assert
      .dom("[data-d-sheet~='consumer-view']")
      .hasAttribute(
        "data-d-sheet",
        /no-pointer-events/,
        "View inherits the port's Root-level inertOutside option"
      );
  });

  test("Handle only exposes expanded state for dismiss actions", async function (assert) {
    const sheet = {
      detents: ["50vh", "100vh"],
      id: "sheet-id",
      isPresented: true,
    };

    await render(
      <template>
        <DSheet.Handle class="step-handle" @sheet={{sheet}} />
        <DSheet.Handle
          class="dismiss-handle"
          @action="dismiss"
          @sheet={{sheet}}
        >
          Custom dismiss label
        </DSheet.Handle>
      </template>
    );

    assert
      .dom(".step-handle")
      .doesNotHaveAttribute(
        "aria-expanded",
        "the default step action does not expose presentation state"
      );
    assert
      .dom(".dismiss-handle")
      .hasAttribute(
        "aria-expanded",
        "true",
        "the dismiss action exposes presentation state"
      );
    assert
      .dom(".step-handle[data-d-sheet~='trigger']")
      .exists("the handle retains Trigger's structural token");
    assert
      .dom(".dismiss-handle > .sr-only")
      .hasText(
        "Custom dismiss label",
        "custom handle content remains visually hidden"
      );
  });

  test("Backdrop and Outlet keep their tokens when the caller updates the attribute", async function (assert) {
    const sheet = trackedObject(createBackdropSheet());
    const token = tracked("first");

    await render(
      <template>
        <DSheet.Backdrop data-d-sheet={{token.value}} @sheet={{sheet}} />
      </template>
    );

    token.value = "second";
    await settled();
    const backdrop =
      "[data-d-sheet~='backdrop'][data-d-sheet~='outlet'][data-d-sheet~='second']";
    assert.dom(backdrop).exists("both structural tokens survive the update");
    assert
      .dom("[data-d-sheet~='first']")
      .doesNotExist("the old token is removed");

    sheet.isStackAnimating = true;
    await settled();
    assert
      .dom(backdrop)
      .hasAttribute(
        "data-d-sheet",
        /animating/,
        "the outlet still tracks animation"
      );
    sheet.isStackAnimating = false;
    await settled();
    assert.dom(backdrop).exists("the backdrop remains after animation");
    assert
      .dom("[data-d-sheet~='animating']")
      .doesNotExist("the animation token is removed");
  });

  test("Outlet merges structural and animation state tokens", async function (assert) {
    const sheet = trackedObject({ isStackAnimating: false });

    await render(
      <template>
        <DSheet.Outlet data-d-sheet="consumer-token" @sheet={{sheet}}>
          Outlet content
        </DSheet.Outlet>
      </template>
    );

    assert
      .dom("[data-d-sheet~='outlet']")
      .hasAttribute(
        "data-d-sheet",
        /consumer-token/,
        "the outlet preserves consumer tokens"
      );
    assert
      .dom("[data-d-sheet~='animating']")
      .doesNotExist("the outlet is initially idle");

    sheet.isStackAnimating = true;
    await settled();

    assert
      .dom("[data-d-sheet~='outlet']")
      .hasAttribute(
        "data-d-sheet",
        /animating/,
        "the outlet reflects animation state"
      );
  });

  test("Outlet scopes travel styles to the sheet lifecycle", async function (assert) {
    const registrations = [];
    const consumerStyle = tracked(
      trustHTML(
        "color: blue; transform-origin: 25% 25%; will-change: contents;"
      )
    );
    const travelAnimation = tracked({
      color: "red",
      opacity: [0, 1],
      scale: [0.8, 1],
      transformOrigin: "0 50%",
    });
    const sheet = trackedObject({
      isPresented: false,
      isStackAnimating: false,
      registerTravelAnimation(animation) {
        registrations.push(animation);
        return () => {};
      },
    });

    await render(
      <template>
        <DSheet.Outlet
          class="travel-lifecycle-outlet"
          style={{consumerStyle.value}}
          @sheet={{sheet}}
          @travelAnimation={{travelAnimation.value}}
        />
      </template>
    );

    const outlet = find(".travel-lifecycle-outlet");

    assert.strictEqual(
      outlet.style.color,
      "blue",
      "the consumer style is retained while the sheet is idle"
    );
    assert.strictEqual(
      outlet.style.willChange,
      "contents",
      "the consumer will-change is retained while the sheet is idle"
    );

    sheet.isPresented = true;
    await settled();

    assert.strictEqual(
      outlet.style.color,
      "red",
      "the travel style is applied while the sheet is active"
    );
    assert.strictEqual(
      outlet.style.transformOrigin,
      "0px 50%",
      "all declarative travel styles follow the lifecycle"
    );
    assert.strictEqual(
      outlet.style.willChange,
      "opacity, transform, contents",
      "composited animation properties extend the consumer hint"
    );
    assert.strictEqual(
      registrations.length,
      1,
      "a lifecycle-only update keeps the animation registration"
    );

    consumerStyle.value = trustHTML(
      "color: green; transform-origin: 40% 40%; will-change: scroll-position;"
    );
    await settled();

    assert.strictEqual(
      outlet.style.color,
      "green",
      "a consumer update can replace an active modifier style"
    );

    travelAnimation.value = {
      color: "red",
      willChange: "layout",
    };
    await settled();

    assert.strictEqual(
      outlet.style.color,
      "red",
      "the replacement configuration layers over the current consumer style"
    );
    assert.strictEqual(
      outlet.style.transformOrigin,
      "40% 40%",
      "configuration replacement does not restore a stale consumer style"
    );
    assert.strictEqual(
      outlet.style.willChange,
      "scroll-position",
      "animation-config willChange does not leak into lifecycle styles"
    );
    assert.strictEqual(
      registrations.length,
      2,
      "the replacement animation is registered once"
    );

    sheet.isPresented = false;
    await settled();

    assert.strictEqual(
      outlet.style.color,
      "green",
      "the current consumer style is restored when the lifecycle ends"
    );
    assert.strictEqual(
      outlet.style.transformOrigin,
      "40% 40%",
      "the current consumer transform origin is retained"
    );
    assert.strictEqual(
      outlet.style.willChange,
      "scroll-position",
      "the current consumer will-change is retained"
    );
  });

  test("Stack Outlet applies stacking styles while sheets are mounted", async function (assert) {
    const stackId = "outlet-style-stack";
    const registry = this.owner.lookup("service:sheet-stack-registry");
    const consumerStyle = tracked(
      trustHTML(
        "color: blue; opacity: 0.4 !important; transform: rotate(5deg) !important; transform-origin: 25% 25%; will-change: contents;"
      )
    );
    const stackingAnimation = {
      color: "red",
      opacity: [1, 0],
      scale: [1, 0.9],
      transformOrigin: "0 50%",
    };

    await render(
      <template>
        <DSheet.Stack.Root @componentId={{stackId}} as |stack|>
          <stack.Outlet
            class="stack-lifecycle-outlet"
            style={{consumerStyle.value}}
            @stackingAnimation={{stackingAnimation}}
          />
        </DSheet.Stack.Root>
      </template>
    );

    const outlet = find(".stack-lifecycle-outlet");
    const stack = registry.stacks.get(stackId);

    assert.strictEqual(
      outlet.style.color,
      "blue",
      "the consumer style is retained while the stack is empty"
    );

    const sheet = { phase: "open" };
    registry.registerSheetWithStack(stackId, sheet);
    registry.activate(sheet);
    await settled();

    assert.strictEqual(
      outlet.style.color,
      "red",
      "the stacking style is applied while a sheet is active"
    );
    assert.strictEqual(
      outlet.style.transformOrigin,
      "0px 50%",
      "mounting a sheet applies the declared transform origin"
    );
    assert.strictEqual(
      outlet.style.willChange,
      "opacity, transform, contents",
      "the stack advertises its composited animation properties"
    );
    assert.strictEqual(
      stack.stackingAnimations.length,
      1,
      "mounting a sheet keeps the animation registration"
    );

    stack.stackingAnimations[0].callback(1);
    consumerStyle.value = trustHTML(
      "color: blue; opacity: 0.6 !important; transform: rotate(15deg) !important; transform-origin: 25% 25%; will-change: contents;"
    );
    await settled();
    stack.stackingAnimations[0].callback(0.5);

    registry.unregisterSheetFromStack(sheet);
    await settled();

    assert.strictEqual(
      outlet.style.color,
      "blue",
      "the consumer style is restored when the stack empties"
    );
    assert.strictEqual(
      outlet.style.transformOrigin,
      "25% 25%",
      "the consumer transform origin is restored"
    );
    assert.strictEqual(
      outlet.style.willChange,
      "contents",
      "the consumer will-change is restored"
    );
    assert.strictEqual(
      outlet.style.transform,
      "rotate(15deg)",
      "the latest consumer transform is restored after the animation"
    );
    assert.strictEqual(
      outlet.style.getPropertyPriority("transform"),
      "important",
      "the consumer transform priority is restored"
    );
    assert.strictEqual(
      outlet.style.opacity,
      "0.6",
      "the latest consumer opacity is restored after the animation"
    );
    assert.strictEqual(
      outlet.style.getPropertyPriority("opacity"),
      "important",
      "the consumer opacity priority is restored"
    );
  });

  test("Outlet preserves animated styles while replacing its configuration", async function (assert) {
    const registrations = [];
    const unregistrations = [];
    const stackingAnimation = tracked({
      scale: [1, 0.933],
      transformOrigin: "0 50%",
    });
    const sheet = {
      isStackAnimating: true,
      sheetStackRegistry: {
        hasMountedSheets: (stackId) => stackId === "configuration-stack",
      },
      stackId: "configuration-stack",
      isPresented: true,
      registerStackingAnimation(animation) {
        registrations.push(animation);
        return () => unregistrations.push(animation);
      },
    };

    await render(
      <template>
        <DSheet.Outlet
          class="configuration-outlet"
          style="transform: rotate(4deg) !important; transform-origin: 25% 25%; will-change: contents;"
          @sheet={{sheet}}
          @stackingAnimation={{stackingAnimation.value}}
        />
      </template>
    );

    const outlet = find(".configuration-outlet");
    registrations[0].callback(1);
    const persistedTransform = outlet.style.transform;

    stackingAnimation.value = {
      scale: [1, 0.933],
      transformOrigin: "50% 0",
    };
    await settled();

    assert.strictEqual(
      outlet.style.transform,
      persistedTransform,
      "the completed transform remains painted across registration changes"
    );
    assert.strictEqual(
      registrations.length,
      2,
      "the replacement animation is registered"
    );
    assert.strictEqual(
      unregistrations.length,
      1,
      "the previous animation is unregistered"
    );
    assert.deepEqual(
      [...registrations[1].animatedProperties],
      ["transform"],
      "the sheet owns the persisted animated property"
    );
    assert.strictEqual(
      outlet.style.transformOrigin,
      "50% 0px",
      "declarative static styles update with the configuration"
    );

    await clearRender();

    assert.strictEqual(
      outlet.style.transformOrigin,
      "25% 25%",
      "the modifier restores the consumer style on destruction"
    );
    assert.strictEqual(
      outlet.style.willChange,
      "contents",
      "the modifier restores the consumer will-change on destruction"
    );
    assert.strictEqual(
      outlet.style.transform,
      "rotate(4deg)",
      "configuration replacement retains the consumer transform for teardown"
    );
    assert.strictEqual(
      outlet.style.getPropertyPriority("transform"),
      "important",
      "configuration replacement retains the consumer transform priority"
    );
  });

  test("Content retains its element when animation arguments change", async function (assert) {
    const stackingAnimation = tracked({
      scale: [1, 0.933],
      transformOrigin: "0 50%",
    });

    await render(
      <template>
        <DSheet.Root as |sheet|>
          <DSheet.View @sheet={{sheet}} @shouldRenderView={{true}}>
            <DSheet.Content
              @sheet={{sheet}}
              @stackingAnimation={{stackingAnimation.value}}
              as |ContentTag|
            >
              <ContentTag class="stable-content">Content</ContentTag>
            </DSheet.Content>
          </DSheet.View>
        </DSheet.Root>
      </template>
    );

    const content = find(".stable-content");

    stackingAnimation.value = {
      scale: [1, 0.933],
      transformOrigin: "50% 0",
    };
    await settled();

    assert.strictEqual(
      find(".stable-content"),
      content,
      "the yielded Content element is not destroyed and recreated"
    );
    assert.notStrictEqual(
      content.style.transformOrigin,
      "0px 50%",
      "the retained element still receives reactive animation arguments"
    );
  });

  test("Content clears its default fill only while a bleeding background is present", async function (assert) {
    const showBackground = tracked(false);

    await render(
      <template>
        <DSheet.Root @inertOutside={{false}} as |sheet|>
          <DSheet.View @sheet={{sheet}} @shouldRenderView={{true}}>
            <DSheet.Content @sheet={{sheet}} as |ContentTag|>
              <ContentTag class="background-aware-content">
                {{#if showBackground.value}}
                  <DSheet.BleedingBackground @sheet={{sheet}} />
                {{/if}}
              </ContentTag>
            </DSheet.Content>
          </DSheet.View>
        </DSheet.Root>
      </template>
    );

    const content = find(".background-aware-content");

    assert.false(
      content.dataset.dSheet.split(" ").includes("bleeding-background-present"),
      "the absent state keeps Content's default fill"
    );
    assert.strictEqual(
      getComputedStyle(content).backgroundColor,
      "rgb(255, 255, 255)",
      "Content is white without a bleeding background"
    );

    showBackground.value = true;
    await settled();

    assert.true(
      content.dataset.dSheet.split(" ").includes("bleeding-background-present"),
      "Content marks the bleeding background as present"
    );
    assert.strictEqual(
      getComputedStyle(content).backgroundColor,
      "rgba(0, 0, 0, 0)",
      "the bleeding background owns the fill"
    );
  });

  test("Content contains overscroll only on the resolved swipe-trap axis", async function (assert) {
    await render(
      <template>
        <DSheet.Root @inertOutside={{false}} as |sheet|>
          <DSheet.View
            @sheet={{sheet}}
            @shouldRenderView={{true}}
            @tracks="left"
          >
            <DSheet.Content @sheet={{sheet}} as |ContentTag|>
              <ContentTag>Content</ContentTag>
            </DSheet.Content>
          </DSheet.View>
        </DSheet.Root>
      </template>
    );

    const scrollContainer = find("[data-d-sheet~='scroll-container']");
    const style = getComputedStyle(scrollContainer);

    assert.false(
      scrollContainer.dataset.dSheet.split(" ").includes("overscroll-contain"),
      "there is no unconditional vertical containment token"
    );
    assert.strictEqual(
      style.overscrollBehaviorX,
      "contain",
      "the horizontal swipe axis is contained"
    );
    assert.strictEqual(
      style.overscrollBehaviorY,
      "auto",
      "the orthogonal axis retains native overscroll"
    );
  });

  test("centered tracks retain effective overshoot when swipe overshoot is disabled", async function (assert) {
    await render(
      <template>
        <DSheet.Root @inertOutside={{false}} as |sheet|>
          <DSheet.View
            @sheet={{sheet}}
            @shouldRenderView={{true}}
            @swipeOvershoot={{false}}
            @swipeTrap={{false}}
            @tracks="vertical"
          >
            <DSheet.Content @sheet={{sheet}} as |ContentTag|>
              <ContentTag>Content</ContentTag>
            </DSheet.Content>
          </DSheet.View>
        </DSheet.Root>
      </template>
    );

    const scrollContainer = find("[data-d-sheet~='scroll-container']");
    const contentWrapper = find("[data-d-sheet~='content-wrapper']");

    assert.false(
      scrollContainer.dataset.dSheet.split(" ").includes("overshoot-inactive"),
      "the centered scroll port does not disable browser overshoot"
    );
    assert.true(
      contentWrapper.dataset.dSheet.split(" ").includes("overshoot-active"),
      "the wrapper reflects the controller's effective overshoot"
    );
    assert.strictEqual(
      getComputedStyle(scrollContainer).overscrollBehaviorY,
      "auto",
      "the centered travel axis retains native overscroll"
    );
  });

  test("Portal does not own Sheet View visibility", async function (assert) {
    const sheet = { isPresented: false };

    await render(
      <template>
        <DSheet.Portal @sheet={{sheet}}>
          <div class="portal-content">Portal content</div>
        </DSheet.Portal>
      </template>
    );

    assert
      .dom(".portal-content")
      .hasText("Portal content", "the portal preserves children while closed");
  });

  test("BleedingBackground delegates animation ownership to Outlet", async function (assert) {
    const presenceChanges = [];
    const registrations = [];
    const cleanups = [];
    const sheet = {
      contentPlacementAttribute: "center",
      isCenteredTrack: true,
      isStackAnimating: false,
      stagingAttribute: "staging-none",
      tracks: "horizontal",
      registerStackingAnimation: (options) => {
        registrations.push({ type: "stacking", options });
        return () => cleanups.push("stacking");
      },
      registerTravelAnimation: (options) => {
        registrations.push({ type: "travel", options });
        return () => cleanups.push("travel");
      },
      setBleedingBackgroundPresent: (present) => {
        presenceChanges.push(present);
      },
    };
    const travelAnimation = {
      opacity: ({ progress }) => progress,
    };
    const stackingAnimation = {
      scale: ({ progress }) => progress,
    };

    await render(
      <template>
        <DSheet.BleedingBackground
          @sheet={{sheet}}
          @stackingAnimation={{stackingAnimation}}
          @travelAnimation={{travelAnimation}}
        >
          Background content
        </DSheet.BleedingBackground>
      </template>
    );

    const background = find("[data-d-sheet~='bleeding-background']");

    assert
      .dom(background)
      .hasAttribute(
        "data-d-sheet",
        /outlet/,
        "the background is also an animation outlet"
      );
    assert
      .dom(background)
      .hasAttribute(
        "data-d-sheet",
        /bleed-disabled/,
        "centered tracks disable background bleed"
      );
    assert
      .dom(background)
      .hasText("Background content", "the background preserves its block");
    assert.deepEqual(
      registrations.map(({ type }) => type).sort(),
      ["stacking", "travel"],
      "both animation types are registered"
    );
    assert.true(
      registrations.every(({ options }) => options.target === background),
      "animations target the bleeding background"
    );
    assert.deepEqual(
      presenceChanges,
      [true],
      "the background registers its presence"
    );

    await clearRender();

    assert.deepEqual(
      cleanups.sort(),
      ["stacking", "travel"],
      "animation registrations are cleaned up"
    );
    assert.deepEqual(
      presenceChanges,
      [true, false],
      "the background unregisters its presence"
    );
  });

  test("Title and Description are semantic animation outlets", async function (assert) {
    const registeredElements = [];
    const animationRegistrations = [];
    const sheet = {
      titleId: "sheet-title",
      descriptionId: "sheet-description",
      registerTitle: (element) => registeredElements.push(element),
      unregisterTitle: () => {},
      registerDescription: (element) => registeredElements.push(element),
      unregisterDescription: () => {},
      registerTravelAnimation: (options) => {
        animationRegistrations.push(options);
        return () => {};
      },
      registerStackingAnimation: () => () => {},
    };
    const travelAnimation = {
      opacity: ({ progress }) => progress,
    };

    await render(
      <template>
        <DSheet.Title @sheet={{sheet}} @travelAnimation={{travelAnimation}}>
          Title
        </DSheet.Title>
        <DSheet.Description
          @sheet={{sheet}}
          @travelAnimation={{travelAnimation}}
        >
          Description
        </DSheet.Description>
      </template>
    );

    assert.dom("h2#sheet-title[data-d-sheet~='outlet']").hasText("Title");
    assert
      .dom("p#sheet-description[data-d-sheet~='outlet']")
      .hasText("Description");
    assert.strictEqual(registeredElements.length, 2, "both elements register");
    assert.strictEqual(
      animationRegistrations.length,
      2,
      "both elements register their travel animation"
    );
  });

  test("centered tracks and overshoot use the mapped geometry", async function (assert) {
    await render(
      <template>
        <div
          class="horizontal-view"
          data-d-sheet="view horizontal"
          hidden
        ></div>
        <div class="vertical-view" data-d-sheet="view vertical" hidden></div>
        <div
          class="left-overshoot"
          data-d-sheet="content-wrapper overshoot-active left"
          style="--d-sheet-travel-size: 100px; --d-sheet-content-travel-axis: 40px; --d-sheet-minimum-snap-distance: 1px; --d-sheet-content-wrapper-overshoot-offset: 10px;"
        ></div>
        <div
          class="right-overshoot"
          data-d-sheet="content-wrapper overshoot-active right"
          style="--d-sheet-travel-size: 100px; --d-sheet-content-travel-axis: 40px; --d-sheet-minimum-snap-distance: 1px; --d-sheet-content-wrapper-overshoot-offset: 10px;"
        ></div>
      </template>
    );

    const horizontalStyle = getComputedStyle(find(".horizontal-view"));
    const verticalStyle = getComputedStyle(find(".vertical-view"));
    const leftOvershootStyle = getComputedStyle(find(".left-overshoot"));
    const rightOvershootStyle = getComputedStyle(find(".right-overshoot"));

    assert.strictEqual(
      horizontalStyle.getPropertyValue("--d-sheet-default-top").trim(),
      "0",
      "the horizontal track starts at the top"
    );
    assert.strictEqual(
      horizontalStyle.getPropertyValue("--d-sheet-default-left").trim(),
      "0",
      "the horizontal track starts at the left"
    );
    assert.strictEqual(
      verticalStyle.getPropertyValue("--d-sheet-default-top").trim(),
      "0",
      "the vertical track starts at the top"
    );
    assert.strictEqual(
      verticalStyle.getPropertyValue("--d-sheet-default-left").trim(),
      "0",
      "the vertical track starts at the left"
    );
    assert.strictEqual(
      leftOvershootStyle.left,
      "59px",
      "left overshoot retains its resting inset"
    );
    assert.strictEqual(
      leftOvershootStyle.right,
      "10px",
      "left overshoot applies the overshoot inset"
    );
    assert.strictEqual(
      rightOvershootStyle.right,
      "59px",
      "right overshoot retains its resting inset"
    );
    assert.strictEqual(
      rightOvershootStyle.left,
      "10px",
      "right overshoot applies the overshoot inset"
    );
  });

  test("centered back spacers retain their measured size", async function (assert) {
    await render(
      <template>
        <div
          class="horizontal-back-spacer"
          data-d-sheet="back-spacer horizontal"
          style="--d-sheet-back-spacer: 73px;"
        ></div>
        <div
          class="vertical-back-spacer"
          data-d-sheet="back-spacer vertical"
          style="--d-sheet-back-spacer: 61px;"
        ></div>
      </template>
    );

    const horizontalStyle = getComputedStyle(find(".horizontal-back-spacer"));
    const verticalStyle = getComputedStyle(find(".vertical-back-spacer"));

    assert.strictEqual(
      horizontalStyle.width,
      "73px",
      "the horizontal spacer uses the measured travel-axis size"
    );
    assert.strictEqual(
      horizontalStyle.height,
      "1px",
      "the horizontal spacer remains one pixel on the cross axis"
    );
    assert.strictEqual(
      verticalStyle.height,
      "61px",
      "the vertical spacer uses the measured travel-axis size"
    );
    assert.strictEqual(
      verticalStyle.width,
      "1px",
      "the vertical spacer remains one pixel on the cross axis"
    );
  });

  test("stack animation suppresses sheet scroll ports without changing snap ownership", async function (assert) {
    await render(
      <template>
        <div data-d-sheet-stack="outlet animating">
          <div
            class="stack-special-wrapper"
            data-d-sheet="scroll-trap-root special-wrapper-root scroll-trap-optimised scroll-horizontal"
          ></div>
          <div
            class="stack-content-scroller"
            data-d-sheet="scroll-container bottom"
          ></div>
        </div>
      </template>
    );

    const wrapperStyle = getComputedStyle(find(".stack-special-wrapper"));
    const scrollerStyle = getComputedStyle(find(".stack-content-scroller"));

    assert.strictEqual(
      wrapperStyle.overflowX,
      "clip",
      "SpecialWrapper scrolling is clipped during stack animation"
    );
    assert.strictEqual(
      scrollerStyle.overflowY,
      "hidden",
      "the main Content scroller is hidden during stack animation"
    );
    assert.strictEqual(
      scrollerStyle.scrollSnapType,
      "y mandatory",
      "animation-state CSS leaves explicit snap disabling to its owner"
    );
  });

  test("secondary scroll traps cover transitions for standalone and stacked sheets", async function (assert) {
    await render(
      <template>
        <div data-d-sheet="view staging-opening">
          <div
            class="standalone-secondary-trap"
            data-d-sheet="scroll-trap-root secondary-scroll-trap no-pointer-events"
          ></div>
        </div>
        <div data-d-sheet="view staging-none">
          <div
            class="idle-secondary-trap"
            data-d-sheet="scroll-trap-root secondary-scroll-trap no-pointer-events"
          ></div>
        </div>
        <div data-d-sheet="view staging-opening">
          <div
            class="pass-through-secondary-trap"
            data-d-sheet="scroll-trap-root secondary-scroll-trap no-pointer-events pass-through"
          ></div>
        </div>
        <div data-d-sheet-stack="outlet animating">
          <div
            class="stack-secondary-trap"
            data-d-sheet="scroll-trap-root secondary-scroll-trap no-pointer-events"
          ></div>
        </div>
      </template>
    );

    const standaloneStyle = getComputedStyle(
      find(".standalone-secondary-trap")
    );
    const idleStyle = getComputedStyle(find(".idle-secondary-trap"));
    const passThroughStyle = getComputedStyle(
      find(".pass-through-secondary-trap")
    );
    const stackStyle = getComputedStyle(find(".stack-secondary-trap"));

    assert.strictEqual(
      standaloneStyle.zIndex,
      "1",
      "standalone staging raises its containment layer"
    );
    assert.strictEqual(
      standaloneStyle.pointerEvents,
      "auto",
      "standalone staging activates the containment layer"
    );
    assert.strictEqual(
      idleStyle.zIndex,
      "-1",
      "an idle standalone sheet leaves the containment layer behind content"
    );
    assert.strictEqual(
      idleStyle.pointerEvents,
      "none",
      "an idle standalone sheet leaves the containment layer inactive"
    );
    assert.strictEqual(
      passThroughStyle.zIndex,
      "-1",
      "pass-through staging leaves the containment layer behind content"
    );
    assert.strictEqual(
      passThroughStyle.pointerEvents,
      "none",
      "pass-through staging leaves outside interactions available"
    );
    assert.strictEqual(
      stackStyle.zIndex,
      "1",
      "stack staging raises the same containment layer"
    );
    assert.strictEqual(
      stackStyle.pointerEvents,
      "auto",
      "stack staging activates the same containment layer"
    );
  });

  test("content wrapper anchoring follows the active vertical track", async function (assert) {
    await render(
      <template>
        <div
          class="top-track-end-placement"
          data-d-sheet="content-wrapper top end"
          style="--d-sheet-travel-size: 100px; --d-sheet-content-travel-axis: 40px; --d-sheet-minimum-snap-distance: 1px;"
        ></div>
        <div
          class="bottom-track-start-placement"
          data-d-sheet="content-wrapper bottom start"
          style="--d-sheet-travel-size: 100px; --d-sheet-content-travel-axis: 40px; --d-sheet-minimum-snap-distance: 1px;"
        ></div>
      </template>
    );

    const topTrackStyle = getComputedStyle(find(".top-track-end-placement"));
    const bottomTrackStyle = getComputedStyle(
      find(".bottom-track-start-placement")
    );

    assert.strictEqual(topTrackStyle.top, "59px", "the top track sets top");
    assert.strictEqual(
      topTrackStyle.alignItems,
      "flex-end",
      "the end placement independently controls alignment"
    );
    assert.strictEqual(
      bottomTrackStyle.bottom,
      "59px",
      "the bottom track sets bottom"
    );
    assert.strictEqual(
      bottomTrackStyle.alignItems,
      "flex-start",
      "the start placement independently controls alignment"
    );
  });

  test("sheet structure does not reset consumer margins", async function (assert) {
    await render(
      <template>
        <div data-d-sheet="content">
          <p class="consumer-content">Consumer content</p>
        </div>
      </template>
    );

    assert.notStrictEqual(
      getComputedStyle(find(".consumer-content")).marginBottom,
      "0px",
      "consumer content keeps its normal block margin"
    );
  });

  test("Backdrop yields its block content", async function (assert) {
    const sheet = createBackdropSheet();

    await render(
      <template>
        <DSheet.Backdrop @sheet={{sheet}}>
          <span class="backdrop-content">Backdrop content</span>
        </DSheet.Backdrop>
      </template>
    );

    assert
      .dom("[data-d-sheet~='backdrop'] .backdrop-content")
      .hasText("Backdrop content", "the backdrop renders its block content");
  });

  test("Backdrop retains its default animation for omitted and null configs", async function (assert) {
    const registrations = [];
    const sheet = createBackdropSheet({
      registerTravelAnimation(options) {
        registrations.push(options);
        return () => {};
      },
    });

    await render(
      <template>
        <DSheet.Backdrop class="omitted-animation" @sheet={{sheet}} />
        <DSheet.Backdrop
          class="null-animation"
          @sheet={{sheet}}
          @travelAnimation={{null}}
        />
      </template>
    );

    assert.strictEqual(
      registrations.length,
      2,
      "both backdrops register a travel animation"
    );

    for (const { config } of registrations) {
      assert.strictEqual(
        typeof config.opacity,
        "function",
        "the default opacity animation is retained"
      );
      assert.strictEqual(
        config.opacity({ progress: 1 }),
        0.33,
        "the default opacity animation is unchanged"
      );
    }
  });

  test("Backdrop keeps its animation registration across equivalent dimming updates", async function (assert) {
    const registrations = [];
    let cleanupCount = 0;
    const themeColorDimming = tracked(false);
    const sheet = createBackdropSheet({
      registerTravelAnimation(options) {
        registrations.push(options);
        return () => cleanupCount++;
      },
    });

    await render(
      <template>
        <DSheet.Backdrop
          @sheet={{sheet}}
          @themeColorDimming={{themeColorDimming.value}}
        />
      </template>
    );

    themeColorDimming.value = undefined;
    await settled();

    assert.strictEqual(
      registrations.length,
      1,
      "the travel animation is not registered again"
    );
    assert.strictEqual(
      cleanupCount,
      0,
      "the existing travel animation remains active"
    );
  });

  test("each Backdrop owns an independent theme-color overlay", async function (assert) {
    const themeColorManager = this.owner.lookup("service:theme-color-manager");
    const overlayUpdates = [];
    const sheet = createBackdropSheet({
      isPresented: true,
    });

    sinon
      .stub(themeColorManager, "getAndStoreUnderlyingThemeColorAsRGBArray")
      .returns(true);
    sinon
      .stub(themeColorManager, "updateThemeColorDimmingOverlay")
      .callsFake((options) => {
        overlayUpdates.push(options);
        return options;
      });
    sinon.stub(themeColorManager, "updateThemeColorDimmingOverlayAlphaValue");
    sinon.stub(themeColorManager, "removeThemeColorDimmingOverlay");
    sinon.stub(capabilities, "isWebKit").value(true);
    sinon
      .stub(capabilities, "isStandaloneWithBlackTranslucent")
      .get(() => false);

    await render(
      <template>
        <DSheet.Backdrop
          class="first-dimming-backdrop"
          @sheet={{sheet}}
          @themeColorDimming="auto"
        />
        <DSheet.Backdrop
          class="second-dimming-backdrop"
          @sheet={{sheet}}
          @themeColorDimming="auto"
        />
      </template>
    );

    assert.strictEqual(overlayUpdates.length, 2, "both overlays register");
    assert.notStrictEqual(
      overlayUpdates[0].dimmingOverlayId,
      overlayUpdates[1].dimmingOverlayId,
      "sibling Backdrops cannot replace each other's overlay"
    );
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
});
