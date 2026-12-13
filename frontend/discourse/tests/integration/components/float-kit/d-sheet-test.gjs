import { tracked } from "@glimmer/tracking";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import {
  click,
  find,
  render,
  settled,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DSheet from "discourse/float-kit/components/d-sheet";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { waitForSheetOpen } from "discourse/tests/helpers/d-sheet-helper";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";

function findSheet(owner) {
  return owner
    .lookup("service:sheet-layer-store")
    .findContainingSheet(find("[data-d-sheet~='view']"));
}

function stubResizeObserver() {
  const callbacks = new Map();
  sinon.stub(window, "ResizeObserver").callsFake((callback) => ({
    observe(element) {
      callbacks.set(element, callback);
    },
    unobserve(element) {
      callbacks.delete(element);
    },
    disconnect() {},
  }));

  return (element) => callbacks.get(element)([{ target: element }]);
}

function assertInlineStyles(assert, element, expected, message) {
  for (const [property, value] of Object.entries(expected)) {
    assert.strictEqual(
      element.style.getPropertyValue(property),
      value,
      `${message} (${property})`
    );
  }
}

module("Integration | Component | FloatKit | DSheet", function (hooks) {
  setupRenderingTest(hooks);
  hooks.afterEach(() => sinon.restore());

  test("an opened sheet remains presented after travel settles", async function (assert) {
    stubResizeObserver();

    await render(
      <template>
        <DSheet.Root @defaultPresented={{true}} as |sheet|>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>Content</ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await waitForSheetOpen();
    const sheetController = findSheet(this.owner);

    assert.true(
      sheetController.dimensions.view.travelAxis.unitless > 1,
      "the first measurement uses the presented view geometry"
    );
    assert.true(
      sheetController.isOpen,
      "the settled travel does not trigger a spurious swipe-out"
    );
    assert.dom("[data-d-sheet~='view']").exists();

    const view = find("[data-d-sheet~='view']");
    const viewRect = view.getBoundingClientRect();
    const contentRect = find(
      "[data-d-sheet~='content']"
    ).getBoundingClientRect();
    const contentIntersectsView =
      contentRect.bottom > viewRect.top && contentRect.top < viewRect.bottom;
    assert.true(
      contentIntersectsView,
      "the settled content intersects its view"
    );
    assert.false(
      view.dataset.dSheet.split(" ").includes("hidden"),
      "the settled view no longer has the staging visibility token"
    );
    assert.notStrictEqual(
      getComputedStyle(view).opacity,
      "0",
      "the settled view remains visible"
    );
  });

  test("opening rerenders do not hide an active travel", async function (assert) {
    const renderCount = tracked(0);
    const hiddenSamples = [];
    const observedRenders = new Set();

    const onTravel = () => {
      const view = find("[data-d-sheet~='view']");
      if (!view) {
        return;
      }

      hiddenSamples.push(view.dataset.dSheet.split(" ").includes("hidden"));
      observedRenders.add(view.dataset.renderCount);
      renderCount.value++;
    };

    await render(
      <template>
        <DSheet.Root @defaultPresented={{true}} as |sheet|>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View
              data-render-count={{renderCount.value}}
              @onTravel={{onTravel}}
              @sheet={{sheet}}
            >
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>Content</ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await waitForSheetOpen();

    assert.true(
      observedRenders.size > 1,
      "travel sampled distinct renders of the view"
    );
    assert.false(
      hiddenSamples.some(Boolean),
      "rerenders never restore the pre-travel hidden token"
    );
    assert.strictEqual(
      find("[data-d-sheet~='view']").dataset.renderCount,
      String(hiddenSamples.length),
      "the view reflects the final travel sample"
    );
  });

  test("a dismiss click during an opening rerender does not interrupt opening", async function (assert) {
    const renderCount = tracked(0);
    const hiddenSamples = [];

    const onTravel = () => {
      const view = find("[data-d-sheet~='view']");
      hiddenSamples.push(view?.dataset.dSheet.split(" ").includes("hidden"));

      if (renderCount.value < 8) {
        renderCount.value++;
      }
    };

    await render(
      <template>
        <DSheet.Root @defaultPresented={{true}} as |sheet|>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View
              data-render-count={{renderCount.value}}
              @onTravel={{onTravel}}
              @sheet={{sheet}}
            >
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <DSheet.Trigger
                    class="dismiss-during-opening"
                    @action="dismiss"
                    @sheet={{sheet}}
                  >
                    Close
                  </DSheet.Trigger>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await waitUntil(() => hiddenSamples.length >= 3, { timeout: 3000 });
    const sheetController = findSheet(this.owner);
    assert.true(
      sheetController.isOpening,
      "the click occurs while the opening travel is active"
    );

    await click(".dismiss-during-opening");
    await waitUntil(() => sheetController.isOpen, {
      timeout: 3000,
    });

    assert.false(
      hiddenSamples.some(Boolean),
      "opening rerenders remain visible throughout the request"
    );
    assert.false(
      sheetController.rootComponent.effectivePresented,
      "the dismiss click updates presentation"
    );
    assert.true(
      sheetController.isOpen,
      "the opening completion still resolves to open"
    );
  });

  test("a resize correction completes before closing travel", async function (assert) {
    const resize = stubResizeObserver();

    await render(
      <template>
        <DSheet.Root @defaultPresented={{true}} as |sheet|>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}} @swipe={{false}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <DSheet.Trigger
                    class="resize-race-close"
                    @action="dismiss"
                    @sheet={{sheet}}
                  >
                    Close
                  </DSheet.Trigger>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await waitForSheetOpen();
    const sheetController = findSheet(this.owner);

    const travel = sinon.spy(
      sheetController.animationTravel,
      "recalculateAndTravel"
    );
    const { content } = sheetController;

    resize(content);
    assert.false(
      travel.called,
      "initial content observation only refreshes geometry"
    );

    resize(content);
    assert.true(
      travel.calledOnce,
      "resize corrects the position before exit travel"
    );

    find(".resize-race-close").click();

    await waitUntil(() => sheetController.isClosedPending, {
      timeout: 3000,
    });

    assert.true(
      sheetController.isClosedPending,
      "the exit travel reaches the pending closed state"
    );
  });

  test("exports title and description components", async function (assert) {
    await render(
      <template>
        <DSheet.Root as |sheet|>
          <DSheet.Trigger @sheet={{sheet}}>Open</DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <DSheet.Title @sheet={{sheet}}>Sheet title</DSheet.Title>
                  <DSheet.Description @sheet={{sheet}}>
                    Sheet description
                  </DSheet.Description>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await click(".btn");
    await waitFor("[data-d-sheet~='view']");

    const view = find("[data-d-sheet~='view']");
    const titleId = view.getAttribute("aria-labelledby");
    const descriptionId = view.getAttribute("aria-describedby");

    assert
      .dom(`#${CSS.escape(titleId)}`)
      .hasText("Sheet title", "the namespace exports DSheet.Title");
    assert
      .dom(`#${CSS.escape(descriptionId)}`)
      .hasText("Sheet description", "the namespace exports DSheet.Description");
  });

  test("omits title and description references when they are not rendered", async function (assert) {
    await render(
      <template>
        <DSheet.Root as |sheet|>
          <DSheet.Trigger @sheet={{sheet}}>Open</DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <p>Content</p>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await click(".btn");
    await waitFor("[data-d-sheet~='view']");

    assert
      .dom("[data-d-sheet~='view']")
      .doesNotHaveAttribute(
        "aria-labelledby",
        "the view does not point at a missing title"
      );
    assert
      .dom("[data-d-sheet~='view']")
      .doesNotHaveAttribute(
        "aria-describedby",
        "the view does not point at a missing description"
      );
  });

  test("updates a controlled active detent while open", async function (assert) {
    const activeDetent = tracked(1);
    const detents = ["30vh", "60vh"];
    const changes = [];

    const onActiveDetentChange = (detent) => {
      changes.push(detent);
    };

    await render(
      <template>
        <DSheet.Root
          @activeDetent={{activeDetent.value}}
          @onActiveDetentChange={{onActiveDetentChange}}
          as |sheet|
        >
          <DSheet.Trigger @sheet={{sheet}}>Open</DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @detents={{detents}} @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>Content</ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await click(".btn");
    await waitForSheetOpen();
    changes.length = 0;
    activeDetent.value = 2;
    await settled();
    await waitUntil(() => changes.includes(2), { timeout: 3000 });

    assert.deepEqual(
      changes,
      [2],
      "the controlled active detent change is reported once"
    );
  });

  test("uses the latest default active detent on first presentation", async function (assert) {
    const defaultActiveDetent = tracked(1);
    const detents = ["30vh"];
    const layers = this.owner.lookup("service:sheet-layer-store");

    await render(
      <template>
        <DSheet.Root
          @componentId="default-detent"
          @defaultActiveDetent={{defaultActiveDetent.value}}
          as |sheet|
        >
          <DSheet.Trigger class="open-updated-default-sheet" @sheet={{sheet}}>
            Open
          </DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @detents={{detents}} @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>Content</ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    defaultActiveDetent.value = 2;
    await settled();

    const { sheet } = layers.getRootByComponentId("default-detent");
    assert.strictEqual(
      sheet.targetDetent,
      2,
      "the closed sheet receives the updated opening detent"
    );

    await click(".open-updated-default-sheet");
    await waitForSheetOpen();

    assert.strictEqual(
      sheet.activeDetent,
      2,
      "the first presentation settles at the latest default detent"
    );
  });

  test("registered automatic layers do not dismiss the sheet", async function (assert) {
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");
    const registerLayer = sheetLayerStore.registerAutomaticLayerElement;
    const unregisterLayer = sheetLayerStore.unregisterAutomaticLayerElement;

    await render(
      <template>
        <div
          class="external-layer"
          {{didInsert registerLayer}}
          {{willDestroy unregisterLayer}}
        >
          <button class="external-layer-button" type="button">Layer</button>
        </div>

        <DSheet.Root as |sheet|>
          <DSheet.Trigger @sheet={{sheet}}>Open</DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <p>Content</p>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await click(".btn");
    await waitForSheetOpen();

    await click(".external-layer-button");

    assert
      .dom("[data-d-sheet~='view']")
      .exists("clicks in registered external layers are ignored");
  });

  test("controlled swipe-out reports dismissed presentation", async function (assert) {
    const presentedChanges = [];

    const onPresentedChange = (presented) => {
      presentedChanges.push(presented);
    };

    await render(
      <template>
        <DSheet.Root
          @onPresentedChange={{onPresentedChange}}
          @presented={{true}}
          as |sheet|
        >
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}} @swipe={{false}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <button type="button">Content</button>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await waitForSheetOpen();
    const sheetController = findSheet(this.owner);

    sheetController.handleSwipeOut();

    assert.deepEqual(
      presentedChanges,
      [false],
      "reaching closed through swipe-out updates the controlled Root"
    );
  });

  test("an inert sheet excludes its Root content from interaction", async function (assert) {
    await render(
      <template>
        <DSheet.Root @defaultPresented={{true}} as |sheet|>
          <DSheet.Trigger class="background-trigger" @sheet={{sheet}}>
            Open
          </DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <button class="sheet-focus-target" type="button">
                    Content
                  </button>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await waitForSheetOpen();

    const trigger = find(".background-trigger");
    assert.true(
      Boolean(trigger.closest("[inert]")),
      "the non-portaled Root content is outside the inert boundary"
    );

    trigger.focus();

    assert
      .dom(".sheet-focus-target")
      .isFocused("the inert trigger cannot take focus from the sheet");
  });

  test("focus containment restores focus and cycles through allowed roots", async function (assert) {
    const sheetLayerStore = this.owner.lookup("service:sheet-layer-store");
    const registerLayer = sheetLayerStore.registerAutomaticLayerElement;
    const unregisterLayer = sheetLayerStore.unregisterAutomaticLayerElement;
    const originalBodyTabIndex = document.body.getAttribute("tabindex");

    try {
      await render(
        <template>
          <div
            class="allowed-layer"
            {{didInsert registerLayer}}
            {{willDestroy unregisterLayer}}
          >
            <button class="allowed-layer-button" type="button">Layer</button>
          </div>
          <DSheet.Root @defaultPresented={{true}} as |sheet|>
            <DSheet.Portal @sheet={{sheet}}>
              <DSheet.View @sheet={{sheet}}>
                <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                  <ContentTag>
                    <button class="contained-button" type="button">
                      Content
                    </button>
                  </ContentTag>
                </DSheet.Content>
              </DSheet.View>
            </DSheet.Portal>
          </DSheet.Root>
        </template>
      );

      await waitForSheetOpen();
      await waitFor("[data-d-sheet~='focus-guard']");
      await settled();

      document.body.tabIndex = -1;
      document.body.focus();

      assert
        .dom(".contained-button")
        .isFocused("programmatic focus outside returns to the sheet");

      const view = find("[data-d-sheet~='view']");
      assert
        .dom("[data-d-sheet~='secondary-scroll-trap']", view)
        .hasAttribute("tabindex", "-1", "Tab skips the empty scroll container");
      view.nextElementSibling.focus();

      assert
        .dom(".allowed-layer-button")
        .isFocused("Tab past the sheet enters the allowed layer");

      find(".allowed-layer").previousElementSibling.focus();

      assert
        .dom(".contained-button")
        .isFocused("Shift+Tab before the allowed layer returns to the sheet");
    } finally {
      if (originalBodyTabIndex === null) {
        document.body.removeAttribute("tabindex");
      } else {
        document.body.setAttribute("tabindex", originalBodyTabIndex);
      }
    }
  });

  test("remaps to the closest detent when detents change", async function (assert) {
    const detents = tracked(["30vh"]);

    await render(
      <template>
        <DSheet.Root
          @defaultActiveDetent={{2}}
          @defaultPresented={{true}}
          as |sheet|
        >
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @detents={{detents.value}} @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>Content</ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await waitForSheetOpen();
    const sheetController = findSheet(this.owner);
    await waitUntil(() => sheetController.activeDetent === 2, {
      timeout: 3000,
    });

    const initialDimensions = sheetController.dimensions;
    detents.value = undefined;
    await settled();
    await waitUntil(
      () =>
        sheetController.dimensions !== initialDimensions &&
        sheetController.dimensions?.detentMarkers.length === 1,
      { timeout: 3000 }
    );

    assert
      .dom("[data-d-sheet~='detent-marker']")
      .exists({ count: 1 }, "obsolete detent markers are removed");
    assert.strictEqual(
      sheetController.dimensions.detentMarkers.length,
      1,
      "dimensions are rebuilt from the updated detents"
    );
    assert.strictEqual(
      sheetController.activeDetent,
      1,
      "the removed active detent maps to the closest remaining detent"
    );
    assert.deepEqual(
      sheetController.currentSegment,
      [1, 1],
      "the resting segment follows the remapped detent"
    );
  });

  test("keeps the open lifecycle active and reopens during the pending window", async function (assert) {
    const detentChanges = [];

    const onActiveDetentChange = (detent) => {
      detentChanges.push(detent);
    };

    await render(
      <template>
        <DSheet.Root @onActiveDetentChange={{onActiveDetentChange}} as |sheet|>
          <DSheet.Trigger class="open-sheet" @sheet={{sheet}}>
            Open
          </DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <DSheet.Trigger
                    class="close-sheet"
                    @action="dismiss"
                    @sheet={{sheet}}
                  >
                    Close
                  </DSheet.Trigger>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await click(".open-sheet");
    await waitForSheetOpen();
    const sheetController = findSheet(this.owner);

    await waitUntil(() => detentChanges.includes(1), { timeout: 3000 });
    detentChanges.length = 0;

    assert.true(
      sheetController.isPresented,
      "the sheet remains presented while open"
    );

    await click(".close-sheet");
    await waitUntil(() => sheetController.isClosedPending, {
      timeout: 3000,
    });
    assert.deepEqual(
      detentChanges,
      [0, 0],
      "dismissal and closing travel each report detent zero"
    );

    assert.false(
      sheetController.isPresented,
      "the sheet is no longer presented during retention"
    );
    assert.false(
      sheetController.safeToUnmount,
      "the sheet stays mounted during the pending window"
    );
    assert
      .dom("[data-d-sheet~='view']")
      .exists("the view remains mounted during the pending window");
    assert.strictEqual(
      find(".open-sheet").closest("[inert]"),
      null,
      "the trigger is interactive during the pending window"
    );

    await click(".open-sheet");
    await waitForSheetOpen();

    assert.strictEqual(
      findSheet(this.owner),
      sheetController,

      "a rapid reopen reuses the pending controller"
    );
    assert.notStrictEqual(
      find(".open-sheet").closest("[inert]"),
      null,
      "the reopened sheet restores its interaction layer"
    );
    assert
      .dom("[data-d-sheet~='view']:not([data-d-sheet~='closed'])")
      .hasAttribute(
        "aria-modal",
        "true",
        "the reopened sheet restores its active modal semantics"
      );
  });

  test("reopens after a scroll dismissal during the pending window", async function (assert) {
    const observations = stubIntersectionObserver();

    await render(
      <template>
        <DSheet.Root as |sheet|>
          <DSheet.Trigger
            class="open-after-scroll-dismiss"
            @sheet={{sheet}}
          >Open</DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>Content</ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await click(".open-after-scroll-dismiss");
    await waitForSheetOpen();

    const view = find("[data-d-sheet~='view']");
    const content = find("[data-d-sheet~='content']");
    const scrollContainer = find("[data-d-sheet~='scroll-container']");
    const sheet = findSheet(this.owner);
    const observation = await waitUntil(
      () => observations.findLast(({ options }) => options?.root === view),
      { timeoutMessage: "the view starts observing dismissal after paint" }
    );
    assert.strictEqual(
      observation.element,
      content,
      "scroll dismissal observes the sheet content"
    );

    const dismissal = observation.trigger({ isIntersecting: false });
    assert.true(sheet.isOpen, "dismissal waits for the next frame");
    assertInlineStyles(
      assert,
      content,
      { "pointer-events": "none" },
      "outgoing content ignores pointer events"
    );
    assertInlineStyles(
      assert,
      scrollContainer,
      {
        "clip-path": "inset(0px)",
        height: "1px",
        width: "1px",
      },
      "the outgoing scroll container collapses"
    );
    assertInlineStyles(
      assert,
      view,
      {
        left: "-100px",
        top: "-100px",
        opacity: "0",
        "pointer-events": "none",
        position: "fixed",
      },
      "the outgoing view moves offscreen"
    );

    await dismissal;
    await waitUntil(() => sheet.isClosedPending, { timeout: 3000 });
    assert.strictEqual(
      find("[data-d-sheet~='view']"),
      view,
      "the concealed view stays mounted during retention"
    );
    assert.strictEqual(
      scrollContainer.style.scrollSnapType,
      "none",
      "the dismissal frame disables snapping"
    );

    await click(".open-after-scroll-dismiss");
    await waitForSheetOpen();

    const reopened = find("[data-d-sheet~='view']");
    assert.strictEqual(
      findSheet(this.owner),
      sheet,
      "the new view reuses the controller"
    );
    assert.notStrictEqual(reopened, view, "the concealed view was replaced");
    assert.false(view.isConnected, "the old view is disconnected");
    assert.true(sheet.isOpen, "the remounted sheet completes its opening");
    assertInlineStyles(
      assert,
      find("[data-d-sheet~='content']"),
      { "pointer-events": "" },
      "content accepts pointer events again"
    );
    assertInlineStyles(
      assert,
      find("[data-d-sheet~='scroll-container']"),
      {
        "clip-path": "",
        height: "",
        width: "",
        "scroll-snap-type": "",
      },
      "the scroll container restores sizing and snapping"
    );
    assertInlineStyles(
      assert,
      reopened,
      {
        left: "",
        top: "",
        opacity: "",
        "pointer-events": "",
        position: "",
      },
      "the reopened view has no dismissal styles"
    );
  });

  test("detects body layers added after an inert sheet", async function (assert) {
    let externalLayer;
    let externalButton;

    try {
      await render(
        <template>
          <DSheet.Root @defaultPresented={{true}} as |sheet|>
            <DSheet.Portal @sheet={{sheet}}>
              <DSheet.View @sheet={{sheet}}>
                <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                  <ContentTag>
                    <p>Content</p>
                  </ContentTag>
                </DSheet.Content>
              </DSheet.View>
            </DSheet.Portal>
          </DSheet.Root>
        </template>
      );

      await waitForSheetOpen();

      externalLayer = document.createElement("div");
      externalLayer.className = "external-body-layer";
      externalButton = document.createElement("button");
      externalButton.type = "button";
      externalButton.className = "external-body-layer-button";
      externalButton.textContent = "Layer";
      externalLayer.appendChild(externalButton);
      document.body.appendChild(externalLayer);

      await settled();
      await waitUntil(() => !externalLayer.inert, { timeout: 3000 });

      await click(externalButton);

      assert
        .dom("[data-d-sheet~='view']")
        .exists("clicks in detected body layers are ignored");
    } finally {
      externalLayer?.remove();
    }
  });

  test("view options return to defaults when args become undefined", async function (assert) {
    const swipe = tracked(false);
    const tracks = tracked("right");
    const onClickOutside = tracked({ dismiss: false });

    await render(
      <template>
        <button class="outside-click-target" type="button">Outside</button>

        <DSheet.Root @defaultPresented={{true}} as |sheet|>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View
              @inertOutside={{false}}
              @onClickOutside={{onClickOutside.value}}
              @sheet={{sheet}}
              @swipe={{swipe.value}}
              @tracks={{tracks.value}}
            >
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  Content
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await waitForSheetOpen();
    const sheetController = findSheet(this.owner);

    assert
      .dom("[data-d-sheet~='scroll-container']")
      .hasAttribute(
        "data-d-sheet",
        /swipe-disabled/,
        "false swipe args disable swiping"
      );
    assert
      .dom("[data-d-sheet~='view']")
      .hasAttribute(
        "data-d-sheet",
        /right/,
        "the explicit track configures the view"
      );
    assert.strictEqual(
      sheetController.dimensions.view.travelAxis.unitless,
      parseFloat(getComputedStyle(find("[data-d-sheet~='view']")).width),
      "initial horizontal dimensions are measured from the rendered track"
    );

    swipe.value = undefined;
    await settled();
    assert
      .dom("[data-d-sheet~='scroll-container'][data-d-sheet~='swipe-disabled']")
      .doesNotExist("undefined swipe restores the default");

    const horizontalDimensions = sheetController.dimensions;
    tracks.value = undefined;
    await settled();
    await waitUntil(
      () =>
        find("[data-d-sheet~='view']")
          ?.dataset.dSheet.split(" ")
          .includes("bottom") &&
        sheetController.dimensions?.view &&
        sheetController.dimensions !== horizontalDimensions
    );

    assert
      .dom("[data-d-sheet~='view']")
      .hasAttribute(
        "data-d-sheet",
        /bottom/,
        "undefined tracks return to the default"
      );
    assert.strictEqual(
      sheetController.dimensions.view.travelAxis.unitless,
      parseFloat(getComputedStyle(find("[data-d-sheet~='view']")).height),
      "vertical dimensions are measured after the rendered track updates"
    );

    await click(".outside-click-target");

    assert
      .dom("[data-d-sheet~='view']")
      .exists("the custom click-outside handler is still active");

    onClickOutside.value = undefined;
    await settled();
    await click(".outside-click-target");
    await waitUntil(() => !find("[data-d-sheet~='view']"), { timeout: 5000 });

    assert
      .dom("[data-d-sheet~='view']")
      .doesNotExist("undefined handlers return to the default behavior");
  });

  test("header close button dismisses the sheet", async function (assert) {
    await render(
      <template>
        <DSheet.Root as |sheet|>
          <DSheet.Trigger @sheet={{sheet}}>Open</DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <DSheet.Header @sheet={{sheet}}>
                    <:left as |Button|>
                      <Button.Close class="header-close" />
                    </:left>
                    <:title>Sheet title</:title>
                  </DSheet.Header>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await click(".btn");
    await waitForSheetOpen();

    assert.dom("[data-d-sheet~='view']").exists("the sheet opens");

    await click(".header-close");
    await waitUntil(() => !find("[data-d-sheet~='view']"), { timeout: 5000 });

    assert.dom("[data-d-sheet~='view']").doesNotExist("the sheet closes");
  });

  test("header close button updates a controlled root", async function (assert) {
    const presented = tracked(false);
    const changes = [];

    const onPresentedChange = (value) => {
      changes.push(value);
      presented.value = value;
    };

    await render(
      <template>
        <DSheet.Root
          @onPresentedChange={{onPresentedChange}}
          @presented={{presented.value}}
          as |sheet|
        >
          <DSheet.Trigger @sheet={{sheet}}>Open</DSheet.Trigger>
          <DSheet.Portal @sheet={{sheet}}>
            <DSheet.View @sheet={{sheet}}>
              <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                <ContentTag>
                  <DSheet.Header @sheet={{sheet}}>
                    <:left as |Button|>
                      <Button.Close class="header-close" />
                    </:left>
                    <:title>Sheet title</:title>
                  </DSheet.Header>
                </ContentTag>
              </DSheet.Content>
            </DSheet.View>
          </DSheet.Portal>
        </DSheet.Root>
      </template>
    );

    await click(".btn");
    await waitForSheetOpen();

    assert.true(presented.value, "the controlled root opens");

    await click(".header-close");
    await waitUntil(() => !find("[data-d-sheet~='view']"), { timeout: 5000 });

    assert.false(presented.value, "the controlled root is dismissed");
    assert.deepEqual(
      changes,
      [true, false],
      "header close emits a single close change"
    );
  });
});
