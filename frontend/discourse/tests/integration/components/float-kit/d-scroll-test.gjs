import { tracked } from "@glimmer/tracking";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DSheet from "discourse/float-kit/components/d-sheet";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";

const SCROLL_CONTAINER = "[data-d-scroll~='scroll-container']";

const ScrollView = <template>
  <DSheet.Scroll.Root as |scroll|>
    {{#unless @hidden}}
      <DSheet.Scroll.View
        @controller={{scroll}}
        @nativeFocusScrollPrevention={{@nativeFocusScrollPrevention}}
        @onFocusInside={{@onFocusInside}}
        @onScrollStart={{@onScrollStart}}
        @safeArea="none"
      >
        <DSheet.Scroll.Content @controller={{scroll}}>
          {{yield}}
        </DSheet.Scroll.Content>
      </DSheet.Scroll.View>
    {{/unless}}
  </DSheet.Scroll.Root>
</template>;

module("Integration | Component | FloatKit | DScroll", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.captureController = (controller) => {
      this.scrollController = controller;
    };
    this.originalScrollbarThickness = document.body.style.getPropertyValue(
      "--d-scroll-ua-scrollbar-thickness"
    );

    this.observations = stubIntersectionObserver();
    this.observedElements = new Set();
    const { observedElements } = this;

    sinon.stub(window, "ResizeObserver").value(
      class {
        observe(element) {
          observedElements.add(element);
        }

        unobserve(element) {
          observedElements.delete(element);
        }

        disconnect() {
          observedElements.clear();
        }
      }
    );
  });

  hooks.afterEach(function () {
    if (this.originalScrollbarThickness) {
      document.body.style.setProperty(
        "--d-scroll-ua-scrollbar-thickness",
        this.originalScrollbarThickness
      );
    } else {
      document.body.style.removeProperty("--d-scroll-ua-scrollbar-thickness");
    }
    sinon.restore();
  });

  test("Root renders its structural wrapper and consumer attributes", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root
          class="consumer-scroll-root"
          data-consumer-attribute="forwarded"
          data-d-scroll="consumer-token"
        >
          <span class="scroll-root-child">Content</span>
        </DSheet.Scroll.Root>
      </template>
    );

    assert
      .dom(".consumer-scroll-root")
      .hasAttribute(
        "data-d-scroll",
        /root/,
        "the root exposes its structural token"
      )
      .hasAttribute(
        "data-d-scroll",
        /consumer-token/,
        "the root preserves consumer tokens"
      )
      .hasAttribute(
        "data-consumer-attribute",
        "forwarded",
        "the root forwards consumer attributes"
      );
    assert
      .dom(".consumer-scroll-root > .scroll-root-child")
      .hasText("Content", "the root renders its block content");
  });

  test("changing consumer tokens preserves the scroll root", async function (assert) {
    const tokens = tracked("first");
    await render(
      <template>
        <DSheet.Scroll.Root
          class="custom-root"
          data-d-scroll={{tokens.value}}
        />
      </template>
    );

    tokens.value = "second";
    await settled();
    assert
      .dom(".custom-root")
      .hasAttribute(
        "data-d-scroll",
        "second root",
        "only the consumer token changes"
      );

    tokens.value = null;
    await settled();
    assert
      .dom(".custom-root")
      .hasAttribute("data-d-scroll", "root", "the structural token remains");
  });

  test("Root and View expose distinct structural boundaries", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            data-d-scroll="consumer-view-token"
            @controller={{scroll}}
            @safeArea="none"
          >
            <DSheet.Scroll.Content
              data-d-scroll="consumer-content-token"
              @controller={{scroll}}
            >
              Content
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    assert.dom("[data-d-scroll~='root']").exists({ count: 1 });
    assert.dom("[data-d-scroll~='view']").exists({ count: 1 });
    assert.false(
      /(?:^|\s)root(?:\s|$)/.test(
        find("[data-d-scroll~='view']").dataset.dScroll
      ),
      "the View does not duplicate Root's structural token"
    );
    assert
      .dom("[data-d-scroll~='view']")
      .hasAttribute("data-d-scroll", /consumer-view-token/)
      .hasAttribute(
        "data-d-scroll",
        /scroll-auto/,
        "the View exposes the default scroll animation variant"
      );
    assert
      .dom("[data-d-scroll~='content']")
      .hasAttribute("data-d-scroll", /consumer-content-token/);
    assert
      .dom(SCROLL_CONTAINER)
      .hasAttribute(
        "data-d-scroll",
        /native-scrollbar/,
        "the scrolling port exposes the default native scrollbar variant"
      );
  });

  test("Content mirrors only consumer data tokens to its scrolling port", async function (assert) {
    const contentToken = tracked("consumer-content-initial overflow-x");
    const showContent = tracked(true);

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <span {{didInsert (fn this.captureController scroll)}}></span>
          <DSheet.Scroll.View @controller={{scroll}} @safeArea="none">
            {{#if showContent.value}}
              <DSheet.Scroll.Content
                class="mirrored-scroll-content"
                data-consumer-attribute="inner-only"
                data-d-scroll={{contentToken.value}}
                @controller={{scroll}}
              >
                Content
              </DSheet.Scroll.Content>
            {{/if}}
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    const initialScrollContainer = find(SCROLL_CONTAINER);
    const initialContent = find(".mirrored-scroll-content");

    assert.true(
      initialScrollContainer.dataset.dScroll
        .split(" ")
        .includes("consumer-content-initial"),
      "the initial consumer token is mirrored to the scrolling port"
    );
    assert.true(
      initialContent.dataset.dScroll
        .split(" ")
        .includes("consumer-content-initial"),
      "the consumer token remains on Content"
    );
    assert.notStrictEqual(
      initialScrollContainer,
      initialContent,
      "the scrolling port and Content remain distinct elements"
    );
    assert.false(
      initialScrollContainer.classList.contains("mirrored-scroll-content"),
      "Content's class is not mirrored"
    );
    assert.false(
      initialScrollContainer.hasAttribute("data-consumer-attribute"),
      "other consumer attributes remain on Content"
    );

    this.scrollController.overflowX = true;
    await settled();

    assert.true(
      initialScrollContainer.dataset.dScroll.split(" ").includes("overflow-x"),
      "the consumer token can become an outer structural token"
    );

    contentToken.value = "consumer-content-initial";
    await settled();

    assert.true(
      initialScrollContainer.dataset.dScroll.split(" ").includes("overflow-x"),
      "removing the consumer token preserves its structural replacement"
    );

    contentToken.value = "consumer-content-initial overflow-x";
    this.scrollController.overflowX = false;
    await settled();

    assert.true(
      initialScrollContainer.dataset.dScroll.split(" ").includes("overflow-x"),
      "the mirror claims a consumer token when structural ownership ends"
    );
    assert.true(
      initialScrollContainer.dataset.dScroll
        .split(" ")
        .includes("no-overflow-x"),
      "the structural no-overflow state remains alongside the consumer token"
    );

    contentToken.value = "consumer-content-updated";
    await settled();

    const updatedOuterTokens =
      initialScrollContainer.dataset.dScroll.split(" ");
    assert.false(
      updatedOuterTokens.includes("consumer-content-initial"),
      "the previous mirrored token is removed"
    );
    assert.true(
      updatedOuterTokens.includes("consumer-content-updated"),
      "the updated consumer token is mirrored"
    );
    assert.true(
      updatedOuterTokens.includes("scroll-container"),
      "the outer structural token is preserved"
    );
    assert.false(
      updatedOuterTokens.includes("overflow-x"),
      "the claimed token is removed when neither consumer nor structure needs it"
    );
    assert.true(
      updatedOuterTokens.includes("no-overflow-x"),
      "removing the collision preserves the structural no-overflow token"
    );

    showContent.value = false;
    await settled();

    const detachedOuterTokens =
      initialScrollContainer.dataset.dScroll.split(" ");
    assert.false(
      detachedOuterTokens.includes("consumer-content-updated"),
      "teardown removes the token owned by the mirror"
    );

    showContent.value = true;
    await settled();

    const replacementScrollContainer = find(SCROLL_CONTAINER);
    assert.notStrictEqual(
      replacementScrollContainer,
      initialScrollContainer,
      "the replacement Content owns a new scrolling port"
    );
    assert.true(
      replacementScrollContainer.dataset.dScroll
        .split(" ")
        .includes("consumer-content-updated"),
      "the current consumer token is mirrored to the replacement port"
    );
  });

  test("Content owns the scrolling port lifecycle", async function (assert) {
    const showContent = tracked(true);

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <span {{didInsert (fn this.captureController scroll)}}></span>
          <DSheet.Scroll.View @controller={{scroll}} @safeArea="none">
            {{#if showContent.value}}
              <DSheet.Scroll.Content @controller={{scroll}}>
                Content
              </DSheet.Scroll.Content>
            {{/if}}
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    const firstScrollPort = this.scrollController.viewElement;
    assert.dom(SCROLL_CONTAINER).exists({ count: 1 });

    showContent.value = false;
    await settled();

    assert
      .dom("[data-d-scroll~='view']")
      .exists("the View boundary remains rendered");
    assert
      .dom(SCROLL_CONTAINER)
      .doesNotExist("removing Content removes its scrolling port");
    assert.strictEqual(
      this.scrollController.viewElement,
      null,
      "the removed scrolling port is unregistered"
    );

    showContent.value = true;
    await settled();

    assert.notStrictEqual(
      this.scrollController.viewElement,
      firstScrollPort,
      "replacing Content registers its new scrolling port"
    );
  });

  test("View measures the user-agent scrollbar thickness", async function (assert) {
    document.body.style.removeProperty("--d-scroll-ua-scrollbar-thickness");

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View @controller={{scroll}} @safeArea="none">
            <DSheet.Scroll.Content @controller={{scroll}}>
              Content
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    assert.true(
      /^\d+px$/.test(
        document.body.style.getPropertyValue(
          "--d-scroll-ua-scrollbar-thickness"
        )
      ),
      "the measured thickness is exposed to scroll ports"
    );
    assert.dom("[data-d-scroll~='scrollbar-measurer']").doesNotExist();
  });

  test("scrollbar shims require a trapped axis without overflow", async function (assert) {
    await render(
      <template>
        <div
          class="x-trap"
          data-d-scroll="scroll-container trap-x overflow-x no-overflow-x no-overflow-y"
        ></div>
        <div
          class="y-trap"
          data-d-scroll="scroll-container trap-y no-overflow-x no-overflow-y"
        ></div>
        <div
          class="x-trap-with-overflow"
          data-d-scroll="scroll-container trap-x no-overflow-x overflow-y"
        ></div>
        <div
          class="y-trap-with-overflow"
          data-d-scroll="scroll-container trap-y overflow-x no-overflow-y"
        ></div>
      </template>
    );

    assert.dom(".x-trap").hasStyle(
      {
        scrollbarWidth: "none",
        overscrollBehaviorX: "none",
        overflowX: "auto",
      },
      "the structural no-overflow token wins over a conflicting consumer token"
    );
    assert
      .dom(".y-trap")
      .hasStyle({ overscrollBehaviorY: "none", overflowY: "auto" });
    assert.dom(".x-trap").hasPseudoElementStyle("::before", { content: '""' });
    assert.dom(".y-trap").hasPseudoElementStyle("::after", { content: '""' });
    assert
      .dom(".x-trap-with-overflow")
      .hasStyle({ scrollbarWidth: "auto" })
      .hasPseudoElementStyle("::before", { content: "none" });
    assert
      .dom(".y-trap-with-overflow")
      .hasPseudoElementStyle("::after", { content: "none" });
  });

  test("sheet animation temporarily disables nested scroll ports", async function (assert) {
    await render(
      <template>
        <div data-d-sheet="outlet animating">
          <div
            class="nested-scroll-port"
            data-d-scroll="scroll-container axis-y"
          ></div>
        </div>
      </template>
    );

    assert.dom(".nested-scroll-port").hasStyle({
      overflowY: "hidden",
      overflowAnchor: "none",
    });
  });

  test("temporarily hidden scrollbars keep their layout space", async function (assert) {
    await render(
      <template>
        <div style="--d-scroll-ua-scrollbar-thickness: 13px;">
          <div data-d-sheet="outlet animating">
            <div
              class="animated-horizontal-scroll-port"
              data-d-scroll="scroll-container axis-x overflow-x native-scrollbar"
            ></div>
            <div
              class="animated-horizontal-scroll-port-without-scrollbar"
              data-d-scroll="scroll-container axis-x overflow-x no-scrollbar"
            ></div>
            <div
              class="animated-horizontal-scroll-port-with-null-scrollbar"
              data-d-scroll="scroll-container axis-x overflow-x"
            ></div>
            <div
              class="animated-vertical-scroll-port"
              data-d-scroll="scroll-container axis-y overflow-y"
            ></div>
          </div>
          <div data-d-sheet="view staging-opening">
            <div
              class="standalone-animated-horizontal-scroll-port"
              data-d-scroll="scroll-container axis-x overflow-x native-scrollbar"
            ></div>
          </div>
          <div
            class="disabled-horizontal-scroll-port"
            data-d-scroll="scroll-container axis-x overflow-x no-scroll-gesture"
          ></div>
          <div
            class="disabled-vertical-scroll-port"
            data-d-scroll="scroll-container axis-y overflow-y no-scroll-gesture"
          ></div>
          <div
            class="disabled-rtl-scroll-port"
            data-d-scroll="scroll-container axis-y overflow-y no-scroll-gesture"
            dir="rtl"
          ></div>
        </div>
      </template>
    );

    assert
      .dom(".animated-horizontal-scroll-port")
      .hasStyle({ paddingBottom: "13px" });
    assert
      .dom(".animated-horizontal-scroll-port-without-scrollbar")
      .hasStyle({ paddingBottom: "0px" });
    assert
      .dom(".animated-horizontal-scroll-port-with-null-scrollbar")
      .hasStyle({ paddingBottom: "0px" });
    assert.dom(".standalone-animated-horizontal-scroll-port").hasStyle({
      paddingBottom: "13px",
      overflowX: "hidden",
    });
    assert
      .dom(".animated-vertical-scroll-port")
      .hasStyle({ paddingRight: "13px" });
    assert
      .dom(".disabled-horizontal-scroll-port")
      .hasStyle({ paddingBottom: "13px" });
    assert
      .dom(".disabled-vertical-scroll-port")
      .hasStyle({ paddingRight: "13px" });
    assert
      .dom(".disabled-rtl-scroll-port")
      .hasStyle(
        { paddingLeft: "13px" },
        "vertical scrollbar compensation follows writing direction"
      );
  });

  test("observes the view, content, and spacers for overflow changes", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View @controller={{scroll}}>
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    for (const token of [
      "scroll-container",
      "content",
      "start-spacer",
      "end-spacer",
    ]) {
      assert.true(
        this.observedElements.has(find(`[data-d-scroll~='${token}']`)),
        `${token} is observed`
      );
    }
  });

  test("keeps gesture overshoot independent from gesture trapping", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            @controller={{scroll}}
            @safeArea="none"
            @scrollGestureOvershoot={{false}}
            @scrollGestureTrap={{false}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='no-overshoot']")
      .exists("overshoot is disabled");
    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='trap-x']")
      .doesNotExist("the x axis remains untrapped");
    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='trap-y']")
      .doesNotExist("the y axis remains untrapped");
    assert
      .dom(SCROLL_CONTAINER)
      .hasStyle(
        { overscrollBehaviorY: "none", overscrollBehaviorX: "auto" },
        "overshoot is disabled only on the scroll axis"
      );
  });

  test("disables the native scroll gesture outside auto mode", async function (assert) {
    const scrollGesture = tracked("snap");

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            @controller={{scroll}}
            @safeArea="none"
            @scrollGesture={{scrollGesture.value}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    assert
      .dom(
        "[data-d-scroll~='scroll-container'][data-d-scroll~='no-scroll-gesture']"
      )
      .exists("snap mode disables the native scroll gesture");

    scrollGesture.value = "auto";
    await settled();

    assert
      .dom(
        "[data-d-scroll~='scroll-container'][data-d-scroll~='no-scroll-gesture']"
      )
      .doesNotExist("auto mode restores the native scroll gesture");
  });

  test("resolves explicit axis gesture traps independently", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            @axis="y"
            @controller={{scroll}}
            @safeArea="none"
            @scrollGestureTrap={{hash x=true y=false}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='trap-x']")
      .exists("the explicit x trap is applied");
    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='trap-y']")
      .doesNotExist("the explicit y value remains untrapped");
  });

  test("updates gesture traps when the view arguments change", async function (assert) {
    const scrollGestureTrap = tracked(false);

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            @controller={{scroll}}
            @safeArea="none"
            @scrollGestureTrap={{scrollGestureTrap.value}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='trap-y']")
      .doesNotExist("the initial gesture trap is disabled");

    scrollGestureTrap.value = true;
    await settled();

    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='trap-y']")
      .exists("the updated gesture trap is enabled");
  });

  test("updates safe-area listener ownership when the arguments change", async function (assert) {
    const safeArea = tracked("none");
    const addEventListener = sinon.spy(
      window.visualViewport,
      "addEventListener"
    );
    const removeEventListener = sinon.spy(
      window.visualViewport,
      "removeEventListener"
    );

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            @controller={{scroll}}
            @safeArea={{safeArea.value}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    const listenersBeforeSafeArea =
      addEventListener.withArgs("resize").callCount;

    safeArea.value = "visual-viewport";
    await settled();

    assert.strictEqual(
      addEventListener.withArgs("resize").callCount,
      listenersBeforeSafeArea + 1,
      "enabling the safe area adds its viewport listener"
    );

    safeArea.value = "none";
    await settled();

    assert.true(
      removeEventListener.withArgs("resize").called,
      "disabling the safe area removes its viewport listener"
    );
  });

  test("reconnects asymmetric gesture observers when trap values change", async function (assert) {
    const scrollGestureTrap = tracked({ yStart: false, yEnd: true });

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            @controller={{scroll}}
            @safeArea="none"
            @scrollGestureTrap={{scrollGestureTrap.value}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    const startSpy = find("[data-d-scroll~='spy-start']");
    const endSpy = find("[data-d-scroll~='spy-end']");

    this.observations.length = 0;
    scrollGestureTrap.value = { yStart: true, yEnd: false };
    await settled();

    const start = this.observations.find(({ element }) => element === startSpy);
    const end = this.observations.find(({ element }) => element === endSpy);
    assert.notStrictEqual(
      start,
      undefined,
      "the replacement observer watches the existing start spy"
    );
    assert.notStrictEqual(
      end,
      undefined,
      "the replacement observer watches the existing end spy"
    );

    await start.trigger({ isIntersecting: false });
    await end.trigger();

    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='trap-y']")
      .doesNotExist("the replacement observer uses the updated end trap");
  });

  test("waits for both gesture spies before treating content as fitting", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            @controller={{scroll}}
            @safeArea="none"
            @scrollGestureTrap={{hash yStart=true yEnd=false}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    const startSpy = find("[data-d-scroll~='spy-start']");
    const start = this.observations.find(({ element }) => element === startSpy);

    await start.trigger();

    assert
      .dom("[data-d-scroll~='scroll-container'][data-d-scroll~='trap-y']")
      .exists("the unseen end spy is not assumed to be intersecting");
  });

  test("horizontal gesture spies occupy opposing grid edges", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            @axis="x"
            @controller={{scroll}}
            @safeArea="none"
            @scrollGestureTrap={{hash xStart=true xEnd=false}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    assert
      .dom("[data-d-scroll~='spy-start']")
      .hasStyle({ gridColumnStart: "-1" });
    assert.dom("[data-d-scroll~='spy-end']").hasStyle({
      gridColumnStart: "auto",
      marginLeft: "-2px",
    });
  });

  test("keeps controller configuration in sync with view arguments", async function (assert) {
    const axis = tracked("y");
    const pageScroll = tracked(false);
    const safeArea = tracked("visual-viewport");
    const scrollAnimationSettings = tracked({ skip: "auto" });

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <span {{didInsert (fn this.captureController scroll)}}></span>
          <DSheet.Scroll.View
            @axis={{axis.value}}
            @controller={{scroll}}
            @pageScroll={{pageScroll.value}}
            @safeArea={{safeArea.value}}
            @scrollAnimationSettings={{scrollAnimationSettings.value}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    const scrollContainer = find(SCROLL_CONTAINER);
    const scrollCalls = [];
    scrollContainer.scrollTo = (options) => scrollCalls.push(options);

    this.scrollController.scrollTo({
      distance: 10,
      animationSettings: { skip: true },
    });

    assert.deepEqual(
      scrollCalls[0],
      { top: 10, behavior: "instant" },
      "the initial axis configures vertical controller methods"
    );

    axis.value = "x";
    await settled();

    this.scrollController.scrollTo({
      distance: 20,
      animationSettings: { skip: true },
    });

    assert.deepEqual(
      scrollCalls[1],
      { left: 20, behavior: "instant" },
      "changing the axis updates controller methods"
    );

    pageScroll.value = true;
    safeArea.value = "none";
    scrollAnimationSettings.value = { skip: false };
    await settled();

    assert.strictEqual(this.scrollController.axis, "x", "the axis updates");
    assert.true(this.scrollController.pageScroll, "page scroll updates");
    assert.strictEqual(
      this.scrollController.safeArea,
      "none",
      "the safe area updates"
    );
    assert.deepEqual(
      this.scrollController.scrollAnimationSettings,
      { skip: false },
      "the animation settings update"
    );
  });

  test("preserves explicit null View arguments", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <span {{didInsert (fn this.captureController scroll)}}></span>
          <DSheet.Scroll.View
            @axis={{null}}
            @controller={{scroll}}
            @nativeFocusScrollPrevention={{null}}
            @nativeScrollbar={{null}}
            @pageScroll={{null}}
            @safeArea={{null}}
            @scrollAnchoring={{null}}
            @scrollAnimationSettings={{null}}
            @scrollGesture={{null}}
            @scrollGestureOvershoot={{null}}
            @scrollGestureTrap={{null}}
            @scrollPadding={{null}}
            @scrollSnapType={{null}}
            @scrollTimelineName={{null}}
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    assert.strictEqual(this.scrollController.axis, null);
    assert.strictEqual(this.scrollController.pageScroll, null);
    assert.strictEqual(this.scrollController.safeArea, null);
    assert.strictEqual(this.scrollController.scrollAnimationSettings, null);

    const scrollContainer = find(SCROLL_CONTAINER);
    assert
      .dom(scrollContainer)
      .doesNotHaveAttribute(
        "data-d-scroll-focus-prevention",
        "null does not enable native focus prevention"
      )
      .hasAttribute("role", "region")
      .hasAttribute("data-d-scroll", /no-scroll-gesture/);
    assert.false(
      /axis-(?:x|y)|no-anchoring|no-overshoot|(?:native|no)-scrollbar|scroll-(?:auto|skip|smooth)/.test(
        scrollContainer.dataset.dScroll
      ),
      "null arguments do not emit default or boolean style variants"
    );
    assert.strictEqual(scrollContainer.style.scrollPadding, "");
    assert.strictEqual(scrollContainer.style.scrollTimeline, "");
    assert.dom("[data-d-scroll~='start-spacer']").doesNotExist();
    assert.dom("[data-d-scroll~='end-spacer']").doesNotExist();

    const scrollCalls = [];
    scrollContainer.scrollTo = (options) => scrollCalls.push(options);
    this.scrollController.scrollTo({
      distance: 10,
      animationSettings: { skip: true },
    });

    assert.deepEqual(
      scrollCalls,
      [{ left: 10, behavior: "instant" }],
      "a null axis scrolls horizontally"
    );
  });

  test("treats a null safe area as the layout viewport", async function (assert) {
    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <span {{didInsert (fn this.captureController scroll)}}></span>
          <DSheet.Scroll.View @controller={{scroll}} @safeArea={{null}}>
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    const handler = this.scrollController.viewOwner.safeAreaHandler;
    sinon.stub(handler, "getEffectiveViewBounds").returns({
      top: 0,
      bottom: 1000,
    });
    sinon.stub(handler, "getVisualViewportBounds").returns({
      top: 0,
      bottom: 400,
    });
    sinon.stub(window, "innerHeight").value(800);
    const startSpacer = find("[data-d-scroll~='start-spacer']");
    const endSpacer = find("[data-d-scroll~='end-spacer']");
    handler.previousStartHeight = 0;
    handler.previousEndHeight = 0;

    handler.update({ scrollIntoPlace: false, scrollBehavior: "instant" });

    assert.strictEqual(startSpacer.style.height, "0px");
    assert.strictEqual(
      endSpacer.style.height,
      "200px",
      "null uses the layout viewport rather than the smaller visual viewport"
    );
  });

  test("owns the document scroll listener while page scrolling", async function (assert) {
    const pageScroll = tracked(false);
    const onScroll = sinon.spy();
    const view = "[data-d-scroll~='view']";
    const spacer = "[data-d-scroll~='start-spacer']";

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <DSheet.Scroll.View
            style="height: 100px;"
            @controller={{scroll}}
            @onScroll={{onScroll}}
            @pageScroll={{pageScroll.value}}
            @safeArea="none"
            @scrollAnchoring={{false}}
            @scrollAnimationSettings={{hash skip=true}}
            @scrollGestureOvershoot={{false}}
            @scrollSnapType="mandatory"
          >
            <DSheet.Scroll.Content @controller={{scroll}}>
              <p>Content</p>
            </DSheet.Scroll.Content>
          </DSheet.Scroll.View>
        </DSheet.Scroll.Root>
      </template>
    );

    document.dispatchEvent(new Event("scroll"));
    assert.false(onScroll.called, "local scrolling ignores document events");

    const root = document.documentElement;
    const {
      overflowAnchor,
      overscrollBehaviorY,
      scrollBehavior,
      scrollSnapType,
    } = getComputedStyle(root);
    assert.dom(view).hasStyle({ height: "100px" });

    pageScroll.value = true;
    await settled();

    assert.dom(`${view}[data-d-scroll~='page-scroll']`).exists();
    assert
      .dom(`${SCROLL_CONTAINER}[data-d-scroll~='page-scroll']`)
      .hasStyle({ overflowY: "visible" });
    assert.notStrictEqual(
      getComputedStyle(find(view)).height,
      "100px",
      "native page scrolling lets the view grow with its content"
    );
    assert.dom(spacer).hasStyle({ width: "0px" });
    assert.dom(root).hasStyle({
      overflowAnchor: "none",
      overscrollBehaviorY: "none",
      scrollBehavior: "auto",
      scrollSnapType: "y mandatory",
    });

    const pageScrollEvent = new Event("scroll");
    document.dispatchEvent(pageScrollEvent);
    assert.true(
      onScroll.calledOnce,
      "document scrolling invokes onScroll once"
    );
    assert.strictEqual(onScroll.firstCall.args[0].nativeEvent, pageScrollEvent);

    pageScroll.value = false;
    await settled();

    assert.dom(`${view}[data-d-scroll~='page-scroll']`).doesNotExist();
    assert.dom(SCROLL_CONTAINER).hasStyle({ overflowY: "auto" });
    assert.dom(view).hasStyle({ height: "100px" });
    assert.dom(spacer).hasStyle({ width: "1px" });
    assert
      .dom(root)
      .hasStyle(
        { overflowAnchor, overscrollBehaviorY, scrollBehavior, scrollSnapType },
        "disabling page scrolling restores the document's scroll styles"
      );

    document.dispatchEvent(new Event("scroll"));
    assert.true(
      onScroll.calledOnce,
      "disabling page scrolling removes the document listener"
    );
  });

  test("unregisters conditional view and content elements", async function (assert) {
    const showScroll = tracked(true);

    await render(
      <template>
        <DSheet.Scroll.Root as |scroll|>
          <span {{didInsert (fn this.captureController scroll)}}></span>
          {{#if showScroll.value}}
            <DSheet.Scroll.View @controller={{scroll}} @safeArea="none">
              <DSheet.Scroll.Content @controller={{scroll}}>
                <p>Content</p>
              </DSheet.Scroll.Content>
            </DSheet.Scroll.View>
          {{/if}}
        </DSheet.Scroll.Root>
      </template>
    );

    const oldView = this.scrollController.viewElement;
    const oldContent = this.scrollController.contentElement;

    showScroll.value = false;
    await settled();

    assert.strictEqual(
      this.scrollController.viewElement,
      null,
      "the removed view is unregistered"
    );
    assert.strictEqual(
      this.scrollController.contentElement,
      null,
      "the removed content is unregistered"
    );
    assert.false(
      this.observedElements.has(oldView),
      "the removed view is no longer observed"
    );
    assert.false(
      this.observedElements.has(oldContent),
      "the removed content is no longer observed"
    );

    showScroll.value = true;
    await settled();

    assert.notStrictEqual(
      this.scrollController.viewElement,
      oldView,
      "a replacement view is registered"
    );
    assert.notStrictEqual(
      this.scrollController.contentElement,
      oldContent,
      "replacement content is registered"
    );
  });

  test("resets scroll state when a conditional View is replaced", async function (assert) {
    const hidden = tracked(false);
    const onScrollStart = sinon.spy();
    const scrolling =
      "[data-d-scroll~='view'][data-d-scroll~='scroll-ongoing']";

    await render(
      <template>
        <ScrollView @hidden={{hidden.value}} @onScrollStart={{onScrollStart}}>
          <p>Content</p>
        </ScrollView>
      </template>
    );

    sinon.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const original = find(SCROLL_CONTAINER);
    original.dispatchEvent(new Event("scroll"));
    await settled();

    assert.dom(scrolling).exists("the initial view is scrolling");
    assert.true(onScrollStart.calledOnce, "the initial scroll starts once");

    hidden.value = true;
    await settled();
    hidden.value = false;
    await settled();

    const replacement = find(SCROLL_CONTAINER);
    assert.notStrictEqual(replacement, original, "the view is replaced");
    assert.dom(scrolling).doesNotExist("the new view starts idle");

    replacement.dispatchEvent(new Event("scroll"));
    await settled();

    assert.true(
      onScrollStart.calledTwice,
      "the new view starts its own scroll"
    );
    assert.dom(scrolling).exists("the replacement view is scrolling");
  });

  test("scroll-start changeDefault updates the event behavior", async function (assert) {
    let scrollStart;
    const onScrollStart = (event) => {
      event.changeDefault({ dismissKeyboard: true });
      scrollStart = event;
    };

    await render(
      <template>
        <ScrollView @onScrollStart={{onScrollStart}}>
          <p>Content</p>
        </ScrollView>
      </template>
    );

    const scrollEvent = new Event("scroll");
    find(SCROLL_CONTAINER).dispatchEvent(scrollEvent);

    assert.true(scrollStart.dismissKeyboard, "changeDefault updates the event");
    assert.strictEqual(
      scrollStart.nativeEvent,
      scrollEvent,
      "the native scroll event is preserved"
    );
  });

  test("scroll end repaints the active text input on iOS", async function (assert) {
    sinon.stub(capabilities, "isIOS").get(() => true);
    await render(
      <template>
        <ScrollView>
          <input data-test-input style="opacity: 0.75 !important" />
        </ScrollView>
      </template>
    );

    const clock = sinon.useFakeTimers({
      toFake: ["setTimeout", "clearTimeout"],
    });
    const inputElement = find("[data-test-input]");
    const opacity = () => [
      inputElement.style.opacity,
      inputElement.style.getPropertyPriority("opacity"),
    ];
    const container = find(SCROLL_CONTAINER);
    inputElement.focus();
    container.dispatchEvent(new Event("scrollend"));

    assert.deepEqual(
      opacity(),
      ["0.9999", "important"],
      "the repaint overrides the input opacity"
    );
    clock.tick(55);
    assert.deepEqual(
      opacity(),
      ["0.75", "important"],
      "the original opacity and priority are restored"
    );

    container.dispatchEvent(new Event("scrollend"));
    inputElement.style.setProperty("opacity", "0.5");
    clock.tick(55);

    assert.deepEqual(
      opacity(),
      ["0.5", ""],
      "a consumer update to opacity and priority is preserved"
    );
  });

  test("destroying View restores a pending iOS repaint", async function (assert) {
    sinon.stub(capabilities, "isIOS").get(() => true);
    const hidden = tracked(false);

    await render(
      <template>
        <ScrollView @hidden={{hidden.value}}>
          <input data-test-input />
        </ScrollView>
      </template>
    );

    sinon.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const inputElement = find("[data-test-input]");
    inputElement.focus();
    find(SCROLL_CONTAINER).dispatchEvent(new Event("scrollend"));
    assert.strictEqual(
      inputElement.style.opacity,
      "0.9999",
      "a repaint is pending"
    );

    hidden.value = true;
    await settled();

    assert.strictEqual(
      inputElement.style.opacity,
      "",
      "destruction restores the detached input immediately"
    );
  });

  test("focus-inside changeDefault updates the event behavior", async function (assert) {
    let focusInside;
    const onFocusInside = (event) => {
      event.changeDefault({ scrollIntoView: false });
      focusInside = event;
    };

    await render(
      <template>
        <ScrollView
          @nativeFocusScrollPrevention={{false}}
          @onFocusInside={{onFocusInside}}
        >
          <input data-test-input />
        </ScrollView>
      </template>
    );

    const focusEvent = new FocusEvent("focusin", { bubbles: true });
    find("[data-test-input]").dispatchEvent(focusEvent);

    assert.false(focusInside.scrollIntoView, "changeDefault updates the event");
    assert.strictEqual(
      focusInside.nativeEvent,
      focusEvent,
      "the native focus event is preserved"
    );
  });

  test("focus-inside runs for non-text descendants", async function (assert) {
    const onFocusInside = sinon.spy();
    await render(
      <template>
        <ScrollView
          @nativeFocusScrollPrevention={{false}}
          @onFocusInside={{onFocusInside}}
        >
          <button data-test-button type="button">Focus target</button>
        </ScrollView>
      </template>
    );

    const focusEvent = new FocusEvent("focusin", { bubbles: true });
    find("[data-test-button]").dispatchEvent(focusEvent);

    assert.true(
      onFocusInside.calledOnce,
      "focus on the button triggers the callback once"
    );
    assert.strictEqual(
      onFocusInside.firstCall.args[0].nativeEvent,
      focusEvent,
      "the callback receives the native focus event"
    );
  });

  test("scroll triggers focus before running an action", async function (assert) {
    const scrollTo = () => assert.step("action");
    const onPress = () => assert.step("press");
    const onClick = () => assert.step("click");

    await render(
      <template>
        <DSheet.Scroll.Root>
          <DSheet.Scroll.Trigger
            class="scroll-trigger"
            @action={{hash type="scroll-to" distance=20}}
            @controller={{hash scrollTo=scrollTo}}
            @onClick={{onClick}}
            @onPress={{onPress}}
          >
            Scroll
          </DSheet.Scroll.Trigger>
        </DSheet.Scroll.Root>
      </template>
    );

    const trigger = find(".scroll-trigger");
    trigger.focus = () => assert.step("focus");
    trigger.click();
    await settled();

    assert.verifySteps(
      ["press", "focus", "action"],
      "a handled action focuses first and does not continue to onClick"
    );
    assert.dom(trigger).hasAttribute("type", "button", "it is a plain button");
    assert
      .dom(trigger)
      .doesNotHaveAttribute(
        "aria-expanded",
        "a scroll action does not expose sheet presentation state"
      )
      .doesNotHaveAttribute(
        "aria-controls",
        "a scroll action does not claim to control a sheet"
      )
      .doesNotHaveAttribute(
        "aria-haspopup",
        "a scroll action does not expose a sheet popup"
      )
      .doesNotHaveAttribute(
        "data-d-sheet",
        "a scroll action has no sheet structural tokens"
      );
  });
});
