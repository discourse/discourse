import { tracked } from "@glimmer/tracking";
import { find, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import DSheet from "discourse/float-kit/components/d-sheet";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { serializedTransformOrigin } from "discourse/tests/helpers/d-sheet-animation";

module("Integration | Component | FloatKit | DSheet | DOM", function (hooks) {
  setupRenderingTest(hooks);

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
      serializedTransformOrigin("0 50%"),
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
    content.style.setProperty("--secondary", "rgb(24, 28, 32)");

    assert.false(
      content.matches("[data-d-sheet~='bleeding-background-present']"),
      "the absent state keeps Content's default fill"
    );
    assert.strictEqual(
      getComputedStyle(content).backgroundColor,
      "rgb(24, 28, 32)",
      "Content uses the theme background without a bleeding background"
    );

    showBackground.value = true;
    await settled();

    assert.true(
      content.matches("[data-d-sheet~='bleeding-background-present']"),
      "Content marks the bleeding background as present"
    );
    assert.strictEqual(
      getComputedStyle(content).backgroundColor,
      "rgba(0, 0, 0, 0)",
      "the bleeding background owns the fill"
    );
  });

  test("Content contains overscroll only on the resolved swipe-trap axis", async function (assert) {
    const overshoot = tracked(true);

    await render(
      <template>
        <DSheet.Root @inertOutside={{false}} as |sheet|>
          <DSheet.View
            @sheet={{sheet}}
            @shouldRenderView={{true}}
            @swipeOvershoot={{overshoot.value}}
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

    assert.false(
      scrollContainer.matches("[data-d-sheet~='overscroll-contain']"),
      "there is no unconditional vertical containment token"
    );
    assert.dom(scrollContainer).hasStyle({
      overscrollBehaviorX: "contain",
      overscrollBehaviorY: "auto",
    });

    overshoot.value = false;
    await settled();

    assert.dom(scrollContainer).hasStyle({
      overscrollBehaviorX: "none",
      overscrollBehaviorY: "auto",
    });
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
      scrollContainer.matches("[data-d-sheet~='overshoot-inactive']"),
      "the centered scroll port does not disable browser overshoot"
    );
    assert.true(
      contentWrapper.matches("[data-d-sheet~='overshoot-active']"),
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

  test("centered tracks start at the top left", async function (assert) {
    await render(
      <template>
        <div
          class="horizontal-view"
          data-d-sheet="view horizontal"
          hidden
        ></div>
        <div class="vertical-view" data-d-sheet="view vertical" hidden></div>
      </template>
    );

    for (const selector of [".horizontal-view", ".vertical-view"]) {
      const style = getComputedStyle(find(selector));
      assert.strictEqual(
        style.getPropertyValue("--d-sheet-default-top").trim(),
        "0",
        `${selector} starts at the top`
      );
      assert.strictEqual(
        style.getPropertyValue("--d-sheet-default-left").trim(),
        "0",
        `${selector} starts at the left`
      );
    }
  });

  test("overshoot only changes the inset opposite the active edge", async function (assert) {
    const opposite = {
      left: "right",
      right: "left",
      top: "bottom",
      bottom: "top",
    };
    const edges = Object.keys(opposite);
    await render(
      <template>
        <div
          style="--d-sheet-travel-size: 100px; --d-sheet-content-travel-axis: 40px; --d-sheet-minimum-snap-distance: 1px; --d-sheet-content-wrapper-overshoot-offset: 10px;"
        >
          {{#each edges as |edge|}}
            <div
              class="active-{{edge}}"
              data-d-sheet="content-wrapper overshoot-active {{edge}}"
            ></div>
            <div
              class="inactive-{{edge}}"
              data-d-sheet="content-wrapper overshoot-inactive {{edge}}"
            ></div>
          {{/each}}
        </div>
      </template>
    );

    for (const edge of edges) {
      assert
        .dom(`.active-${edge}`)
        .hasStyle({ [edge]: "59px", [opposite[edge]]: "10px" });
      assert
        .dom(`.inactive-${edge}`)
        .hasStyle({ [edge]: "59px", [opposite[edge]]: "0px" });
    }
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

    assert
      .dom(".horizontal-back-spacer")
      .hasStyle({ width: "73px", height: "1px" });
    assert
      .dom(".vertical-back-spacer")
      .hasStyle({ height: "61px", width: "1px" });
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

    assert.dom(".stack-special-wrapper").hasStyle({ overflowX: "clip" });
    assert.dom(".stack-content-scroller").hasStyle({
      overflowY: "hidden",
      scrollSnapType: "y mandatory",
    });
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

    const active = { zIndex: "1", pointerEvents: "auto" };
    const inactive = { zIndex: "-1", pointerEvents: "none" };

    assert.dom(".standalone-secondary-trap").hasStyle(active);
    assert.dom(".stack-secondary-trap").hasStyle(active);
    assert.dom(".idle-secondary-trap").hasStyle(inactive);
    assert.dom(".pass-through-secondary-trap").hasStyle(inactive);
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

    assert
      .dom(".top-track-end-placement")
      .hasStyle({ top: "59px", alignItems: "flex-end" });
    assert
      .dom(".bottom-track-start-placement")
      .hasStyle({ bottom: "59px", alignItems: "flex-start" });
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
});
