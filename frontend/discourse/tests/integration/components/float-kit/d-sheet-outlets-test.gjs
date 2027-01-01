import { tracked } from "@glimmer/tracking";
import { trackedObject } from "@ember/reactive/collections";
import { trustHTML } from "@ember/template";
import { clearRender, find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DSheet from "discourse/float-kit/components/d-sheet";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { serializedTransformOrigin } from "discourse/tests/helpers/d-sheet-animation";
import { withWebKitThemeColor } from "discourse/tests/helpers/d-sheet-helper";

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

module(
  "Integration | Component | FloatKit | DSheet | Outlets",
  function (hooks) {
    setupRenderingTest(hooks);
    hooks.afterEach(() => sinon.restore());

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

    test.each(
      "a caller can change its animation token while the sheet animates",
      {
        "claim the token": {
          before: "first",
          after: "second animating",
          retained: true,
        },
        "withdraw the token": {
          before: "first animating",
          after: "second",
          retained: false,
        },
      },
      async function (assert, { before, after, retained }) {
        const sheet = trackedObject(
          createBackdropSheet({ isStackAnimating: true })
        );
        const token = tracked(before);
        await render(
          <template>
            <DSheet.Backdrop data-d-sheet={{token.value}} @sheet={{sheet}} />
          </template>
        );

        token.value = after;
        await settled();
        assert
          .dom("[data-d-sheet~='animating']")
          .exists("the sheet still owns the token");

        sheet.isStackAnimating = false;
        await settled();
        const backdrop = find(
          "[data-d-sheet~='backdrop'][data-d-sheet~='outlet'][data-d-sheet~='second']"
        );
        assert.strictEqual(
          backdrop.matches("[data-d-sheet~='animating']"),
          retained,
          "only the latest caller tokens remain after animation"
        );
      }
    );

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
        serializedTransformOrigin("0 50%"),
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
        serializedTransformOrigin("40% 40%"),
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
        serializedTransformOrigin("40% 40%"),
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
        serializedTransformOrigin("0 50%"),
        "mounting a sheet applies the declared transform origin"
      );
      assert.strictEqual(
        outlet.style.willChange,
        "opacity, transform, contents",
        "the stack advertises its composited animation properties"
      );
      assert.strictEqual(
        stack.stackingAnimations.size,
        1,
        "mounting a sheet keeps the animation registration"
      );

      stack.aggregatedStackingCallback(1);
      consumerStyle.value = trustHTML(
        "color: blue; opacity: 0.6 !important; transform: rotate(15deg) !important; transform-origin: 25% 25%; will-change: contents;"
      );
      await settled();
      stack.aggregatedStackingCallback(0.5);

      registry.unregisterSheetFromStack(sheet);
      await settled();

      assert.strictEqual(
        outlet.style.color,
        "blue",
        "the consumer style is restored when the stack empties"
      );
      assert.strictEqual(
        outlet.style.transformOrigin,
        serializedTransformOrigin("25% 25%"),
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
        serializedTransformOrigin("50% 0"),
        "declarative static styles update with the configuration"
      );

      await clearRender();

      assert.strictEqual(
        outlet.style.transformOrigin,
        serializedTransformOrigin("25% 25%"),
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
      assert.strictEqual(
        registeredElements.length,
        2,
        "both elements register"
      );
      assert.strictEqual(
        animationRegistrations.length,
        2,
        "both elements register their travel animation"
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

    test("non-auto dimming modes keep the same backdrop animation on WebKit", async function (assert) {
      const themeColorDimming = tracked(true);
      const sheet = createBackdropSheet({
        isPresented: true,
        registerTravelAnimation() {
          assert.step("register");
          return () => assert.step("unregister");
        },
      });

      await withWebKitThemeColor(async (meta) => {
        await render(
          <template>
            <DSheet.Backdrop
              @sheet={{sheet}}
              @themeColorDimming={{themeColorDimming.value}}
            />
          </template>
        );
        assert.strictEqual(
          meta.content,
          "#fff",
          "true does not opt into auto dimming"
        );

        themeColorDimming.value = false;
        await settled();
        themeColorDimming.value = undefined;
        await settled();
        assert.verifySteps(
          ["register"],
          "the original animation remains active"
        );

        await clearRender();
        assert.verifySteps(["unregister"]);
      });
    });

    test.each(
      "WebKit dimming follows the interpolated backdrop opacity",
      {
        tween: ({ tween }) => tween(0, 0.5),
        decimals: ["0.1", "0.4"],
        percentages: ["10%", "40%"],
        mixed: ["10%", 0.4],
        expressions: ["calc(0.1)", "calc(0.4)"],
      },
      async function (assert, opacity) {
        const animations = [];
        const sheet = createBackdropSheet({
          isPresented: true,
          registerTravelAnimation({ callback }) {
            animations.push(callback);
            return () => {};
          },
        });
        const travelAnimation = { opacity };
        await withWebKitThemeColor(async (meta) => {
          await render(
            <template>
              <DSheet.Backdrop
                style="background-color: black;"
                @sheet={{sheet}}
                @themeColorDimming="auto"
                @travelAnimation={{travelAnimation}}
              />
            </template>
          );

          for (const animate of animations) {
            animate(0.5);
          }
          assert
            .dom("[data-d-sheet~='backdrop']")
            .hasStyle(
              { opacity: "0.25" },
              "the backdrop uses the midpoint opacity"
            );
          assert.strictEqual(
            meta.content,
            "rgb(191,191,191)",
            "the page color uses the resolved CSS opacity"
          );
        });
      }
    );

    test("each Backdrop owns an independent theme-color overlay", async function (assert) {
      const animations = [];
      const sheet = createBackdropSheet({
        isPresented: true,
        registerTravelAnimation({ callback }) {
          animations.push(callback);
          return () => {};
        },
      });
      const travelAnimation = { opacity: [0, 0.5] };
      await withWebKitThemeColor(async (meta) => {
        await render(
          <template>
            <DSheet.Backdrop
              style="background-color: black;"
              @sheet={{sheet}}
              @themeColorDimming="auto"
              @travelAnimation={{travelAnimation}}
            />
            <DSheet.Backdrop
              style="background-color: black;"
              @sheet={{sheet}}
              @themeColorDimming="auto"
              @travelAnimation={{hash properties=travelAnimation}}
            />
          </template>
        );

        for (const animate of animations) {
          animate(1);
        }
        assert.strictEqual(
          meta.content,
          "rgb(64,64,64)",
          "flat and nested opacity settings each halve the brightness"
        );
      });
    });
  }
);
