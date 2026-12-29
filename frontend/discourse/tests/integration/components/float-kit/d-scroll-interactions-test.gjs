import { tracked } from "@glimmer/tracking";
import { click, find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DScroll from "discourse/float-kit/components/d-scroll";
import DSheet from "discourse/float-kit/components/d-sheet";
import { capabilities } from "discourse/services/capabilities";
import {
  SCROLL_CONTAINER,
  ScrollView,
  setupDScrollTest,
} from "discourse/tests/helpers/d-scroll-helper";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";

module(
  "Integration | Component | FloatKit | DScroll | Interactions",
  function (hooks) {
    setupDScrollTest(hooks);

    test("keeps gesture overshoot independent from gesture trapping", async function (assert) {
      await render(
        <template>
          <ScrollView
            @scrollGestureOvershoot={{false}}
            @scrollGestureTrap={{false}}
          >
            <p>Content</p>
          </ScrollView>
        </template>
      );

      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='no-overshoot']`)
        .exists("overshoot is disabled");
      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-x']`)
        .doesNotExist("the x axis remains untrapped");
      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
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
          <ScrollView @scrollGesture={{scrollGesture.value}}>
            <p>Content</p>
          </ScrollView>
        </template>
      );

      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='no-scroll-gesture']`)
        .exists("snap mode disables the native scroll gesture");

      scrollGesture.value = "auto";
      await settled();

      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='no-scroll-gesture']`)
        .doesNotExist("auto mode restores the native scroll gesture");
    });

    test("resolves explicit axis gesture traps independently", async function (assert) {
      await render(
        <template>
          <ScrollView @axis="y" @scrollGestureTrap={{hash x=true y=false}}>
            <p>Content</p>
          </ScrollView>
        </template>
      );

      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-x']`)
        .exists("the explicit x trap is applied");
      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .doesNotExist("the explicit y value remains untrapped");
    });

    test("updates gesture traps when the view arguments change", async function (assert) {
      const scrollGestureTrap = tracked(false);

      await render(
        <template>
          <ScrollView @scrollGestureTrap={{scrollGestureTrap.value}}>
            <p>Content</p>
          </ScrollView>
        </template>
      );

      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .doesNotExist("the initial gesture trap is disabled");
      assert
        .dom("[data-d-scroll~='content'][data-d-scroll~='trap-y']")
        .doesNotExist("the content starts untrapped");

      scrollGestureTrap.value = true;
      await settled();

      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .exists("the updated gesture trap is enabled");
      assert
        .dom(
          "[data-d-scroll~='content'][data-d-scroll~='trap-x'][data-d-scroll~='trap-y']"
        )
        .exists("the content applies both updated traps");
    });

    test("reconnects asymmetric gesture observers when trap values change", async function (assert) {
      const observations = stubIntersectionObserver();
      const scrollGestureTrap = tracked({ yStart: false, yEnd: true });

      await render(
        <template>
          <ScrollView @scrollGestureTrap={{scrollGestureTrap.value}}>
            <p>Content</p>
          </ScrollView>
        </template>
      );

      const startSpy = find("[data-d-scroll~='spy-start']");
      const endSpy = find("[data-d-scroll~='spy-end']");

      const previousStart = observations.find(
        ({ element }) => element === startSpy
      );
      const previousEnd = observations.find(
        ({ element }) => element === endSpy
      );
      await previousEnd.trigger();
      observations.length = 0;
      scrollGestureTrap.value = { yStart: true, yEnd: false };
      await settled();

      const start = observations.find(({ element }) => element === startSpy);
      const end = observations.find(({ element }) => element === endSpy);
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

      await start.trigger();
      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .exists("the new observer starts without the old end measurement");

      await previousStart.trigger();
      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .exists("a late delivery from the old observer cannot change the trap");

      await start.trigger({ isIntersecting: false });
      await end.trigger();

      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .doesNotExist("the replacement observer uses the updated end trap");
    });

    test("waits for both gesture spies before treating content as fitting", async function (assert) {
      const observations = stubIntersectionObserver();
      await render(
        <template>
          <ScrollView @scrollGestureTrap={{hash yStart=true yEnd=false}}>
            <p>Content</p>
          </ScrollView>
        </template>
      );

      const startSpy = find("[data-d-scroll~='spy-start']");
      const start = observations.find(({ element }) => element === startSpy);

      await start.trigger();

      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .exists("the unseen end spy is not assumed to be intersecting");

      const endSpy = find("[data-d-scroll~='spy-end']");
      const end = observations.find(({ element }) => element === endSpy);
      await end.trigger();
      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .doesNotExist("visible spies on both edges mean the content fits");

      await end.trigger({ isIntersecting: false });
      assert
        .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-y']`)
        .exists("the start trap returns when only the end spy leaves");
    });

    test.each(
      "the horizontal end trap follows the active edge",
      { horizontal: "x", "explicit null": null },
      async function (assert, axis) {
        const observations = stubIntersectionObserver();
        await render(
          <template>
            <ScrollView @axis={{axis}} @scrollGestureTrap={{hash xEnd=true}}>
              <p>Content</p>
            </ScrollView>
          </template>
        );

        const endSpy = find("[data-d-scroll~='spy-end']");
        const end = observations.find(({ element }) => element === endSpy);
        await end.trigger();

        assert
          .dom(`${SCROLL_CONTAINER}[data-d-scroll~='trap-x']`)
          .exists("the observed end enables horizontal trapping");
      }
    );

    test.each(
      "only the gesture spy at the current edge is visible",
      {
        "horizontal LTR": { axis: "x", dir: "ltr" },
        "horizontal RTL": { axis: "x", dir: "rtl" },
        "vertical LTR": { axis: "y", dir: "ltr" },
        "vertical RTL": { axis: "y", dir: "rtl" },
      },
      async function (assert, { axis, dir }) {
        await render(
          <template>
            <div dir={{dir}}>
              <ScrollView
                @axis={{axis}}
                @scrollGestureTrap={{hash xEnd=true yEnd=true}}
              >
                <div style="width: 360px; height: 360px;"></div>
              </ScrollView>
            </div>
          </template>
        );

        const port = find(SCROLL_CONTAINER);
        port.style.width = "120px";
        port.style.height = "120px";
        const bounds = port.getBoundingClientRect();
        function visibleEdges() {
          return ["start", "end"].filter((edge) => {
            const spy = find(`[data-d-scroll~='spy-${edge}']`);
            const rect = spy.getBoundingClientRect();
            return (
              rect.left >= bounds.left &&
              rect.right <= bounds.right &&
              rect.top >= bounds.top &&
              rect.bottom <= bounds.bottom
            );
          });
        }

        assert.deepEqual(visibleEdges(), ["start"], "the initial edge");
        const left = dir === "rtl" ? -360 : 360;
        port.scrollTo({
          left: axis === "x" ? left : 0,
          top: axis === "y" ? 360 : 0,
          behavior: "instant",
        });
        assert.deepEqual(visibleEdges(), ["end"], "the opposite edge");
      }
    );

    test("safe area spacers follow the current viewport and axis", async function (assert) {
      sinon.stub(capabilities, "isAndroid").value(true);
      const axis = tracked("y");
      const safeArea = tracked("none");
      const start = "[data-d-scroll~='start-spacer']";
      const end = "[data-d-scroll~='end-spacer']";

      await render(
        <template>
          <DScroll.Root as |scroll|>
            <DScroll.View
              @axis={{axis.value}}
              @controller={{scroll}}
              @safeArea={{safeArea.value}}
            >
              <DScroll.Content @controller={{scroll}}>Content</DScroll.Content>
            </DScroll.View>
          </DScroll.Root>
        </template>
      );

      sinon.stub(find(SCROLL_CONTAINER), "getBoundingClientRect").returns({
        top: -20,
        bottom: window.innerHeight + 80,
      });
      safeArea.value = "layout-viewport";
      await settled();
      assert.dom(start).hasStyle({ height: "20px" }, "the top inset applies");
      assert.dom(end).hasStyle({ height: "80px" }, "the bottom inset applies");

      safeArea.value = "none";
      await settled();
      assert.dom(start).hasStyle({ height: "0px" }, "the top inset clears");
      assert.dom(end).hasStyle({ height: "0px" }, "the bottom inset clears");

      safeArea.value = "layout-viewport";
      await settled();
      axis.value = "x";
      await settled();
      assert
        .dom(start)
        .doesNotExist("horizontal scrolling removes the start spacer");
      assert
        .dom(end)
        .doesNotExist("horizontal scrolling removes the end spacer");

      axis.value = "y";
      await settled();
      assert.dom(start).hasStyle({ height: "20px" }, "the top inset returns");
      assert.dom(end).hasStyle({ height: "80px" }, "the bottom inset returns");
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

      assert.true(
        scrollStart.dismissKeyboard,
        "changeDefault updates the event"
      );
      assert.strictEqual(
        scrollStart.nativeEvent,
        scrollEvent,
        "the native scroll event is preserved"
      );
    });

    async function renderIOSInput() {
      sinon.stub(capabilities, "isIOS").get(() => true);
      const hidden = tracked(false);

      await render(
        <template>
          <ScrollView @hidden={{hidden.value}}>
            <input data-test-input />
          </ScrollView>
        </template>
      );

      const clock = sinon.useFakeTimers({
        toFake: ["setTimeout", "clearTimeout"],
      });
      const inputElement = find("[data-test-input]");
      const container = find(SCROLL_CONTAINER);
      inputElement.focus();
      const scrollEnd = () => container.dispatchEvent(new Event("scrollend"));
      return { clock, hidden, inputElement, scrollEnd };
    }

    test("scroll end repaints the active text input on iOS", async function (assert) {
      const { clock, inputElement, scrollEnd } = await renderIOSInput();
      inputElement.style.setProperty("opacity", "0.75", "important");
      const opacity = () => [
        inputElement.style.opacity,
        inputElement.style.getPropertyPriority("opacity"),
      ];

      scrollEnd();
      assert.deepEqual(
        opacity(),
        ["0.9999", "important"],
        "the repaint overrides the input opacity"
      );
      clock.tick(54);
      scrollEnd();
      clock.tick(1);
      assert.strictEqual(
        inputElement.style.opacity,
        "0.9999",
        "the second scroll extends the repaint"
      );
      clock.tick(54);
      assert.deepEqual(
        opacity(),
        ["0.75", "important"],
        "the original opacity and priority are restored"
      );

      scrollEnd();
      inputElement.style.setProperty("opacity", "0.5");
      clock.tick(55);
      assert.deepEqual(
        opacity(),
        ["0.5", ""],
        "a consumer update to opacity and priority is preserved"
      );
    });

    test("destroying View restores a pending iOS repaint", async function (assert) {
      const { hidden, inputElement, scrollEnd } = await renderIOSInput();
      scrollEnd();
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

      assert.false(
        focusInside.scrollIntoView,
        "changeDefault updates the event"
      );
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

    test("a custom trigger forwards a relative scroll and respects cancellation", async function (assert) {
      const scrollBy = sinon.spy();
      const onClick = sinon.spy();
      let enabled = true;
      const onPress = ({ changeDefault }) => {
        changeDefault({ runAction: enabled });
      };

      await render(
        <template>
          <DScroll.Trigger
            @action={{hash type="scroll-by" progress=0.5}}
            @asChild={{true}}
            @controller={{hash scrollBy=scrollBy}}
            @onClick={{onClick}}
            @onPress={{onPress}}
            as |trigger|
          >
            <button
              type="button"
              {{on "click" trigger.handlePress}}
            >More</button>
          </DScroll.Trigger>
        </template>
      );

      assert.dom("button").exists({ count: 1 });
      await click("button");
      assert.true(scrollBy.calledOnceWith(sinon.match({ progress: 0.5 })));
      assert.false(onClick.called);

      enabled = false;
      await click("button");
      assert.true(scrollBy.calledOnce, "the cancelled press does not scroll");
      assert.true(onClick.calledOnce, "the caller handles the cancelled press");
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
      assert
        .dom(trigger)
        .hasAttribute("type", "button", "it is a plain button");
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
  }
);
