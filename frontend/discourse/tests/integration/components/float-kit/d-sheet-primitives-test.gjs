import { tracked } from "@glimmer/tracking";
import {
  clearRender,
  click,
  find,
  render,
  rerender,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DSheet from "discourse/float-kit/components/d-sheet";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

function createLabelSheet(prefix) {
  return {
    descriptionId: `${prefix}-description`,
    registerDescription: sinon.spy(),
    registerTitle: sinon.spy(),
    titleId: `${prefix}-title`,
    unregisterDescription: sinon.spy(),
    unregisterTitle: sinon.spy(),
  };
}

module(
  "Integration | Component | FloatKit | DSheet | Primitives",
  function (hooks) {
    setupRenderingTest(hooks);

    test("BleedingBackground transfers presence when its sheet changes", async function (assert) {
      const firstChanges = [];
      const secondChanges = [];
      const sheet = tracked({
        setBleedingBackgroundPresent: (present) => firstChanges.push(present),
      });

      await render(
        <template>
          <DSheet.BleedingBackground @sheet={{sheet.value}} />
        </template>
      );

      assert.deepEqual(
        firstChanges,
        [true],
        "the initial sheet owns the background presence"
      );

      sheet.value = {
        setBleedingBackgroundPresent: (present) => secondChanges.push(present),
      };
      await rerender();

      assert.deepEqual(
        firstChanges,
        [true, false],
        "the replaced sheet releases the background presence"
      );
      assert.deepEqual(
        secondChanges,
        [true],
        "the replacement sheet receives the background presence"
      );

      await clearRender();

      assert.deepEqual(
        secondChanges,
        [true, false],
        "the current sheet releases the background on teardown"
      );
    });

    test("Title and Description transfer their registrations when the sheet changes", async function (assert) {
      const firstSheet = createLabelSheet("first");
      const secondSheet = createLabelSheet("second");
      const sheet = tracked(firstSheet);

      await render(
        <template>
          <DSheet.Title @sheet={{sheet.value}}>Title</DSheet.Title>
          <DSheet.Description @sheet={{sheet.value}}>
            Description
          </DSheet.Description>
        </template>
      );

      const title = find("h2");
      const description = find("p");

      assert.true(
        firstSheet.registerTitle.calledOnceWithExactly(title),
        "the initial sheet registers the title"
      );
      assert.true(
        firstSheet.registerDescription.calledOnceWithExactly(description),
        "the initial sheet registers the description"
      );

      sheet.value = secondSheet;
      await rerender();

      assert.true(
        firstSheet.unregisterTitle.calledOnceWithExactly(title),
        "the replaced sheet unregisters the title"
      );
      assert.true(
        firstSheet.unregisterDescription.calledOnceWithExactly(description),
        "the replaced sheet unregisters the description"
      );
      assert.true(
        secondSheet.registerTitle.calledOnceWithExactly(title),
        "the replacement sheet registers the existing title"
      );
      assert.true(
        secondSheet.registerDescription.calledOnceWithExactly(description),
        "the replacement sheet registers the existing description"
      );
      assert
        .dom(title)
        .hasAttribute("id", "second-title", "the title ID updates");
      assert
        .dom(description)
        .hasAttribute("id", "second-description", "the description ID updates");

      await clearRender();

      assert.true(
        secondSheet.unregisterTitle.calledOnceWithExactly(title),
        "the current sheet unregisters the title on teardown"
      );
      assert.true(
        secondSheet.unregisterDescription.calledOnceWithExactly(description),
        "the current sheet unregisters the description on teardown"
      );
    });

    test("element registrations survive rerenders", async function (assert) {
      const registrationVersion = tracked(0);
      const sheet = {
        registerTitle: sinon.spy(() => registrationVersion.value),
        unregisterTitle: sinon.spy(),
      };

      await render(
        <template>
          <DSheet.Title @sheet={{sheet}}>Title</DSheet.Title>
        </template>
      );

      const title = find("h2");
      registrationVersion.value++;
      await rerender();

      assert.true(
        sheet.registerTitle.calledOnceWithExactly(title),
        "rerendering does not register the same element again"
      );
      assert.true(
        sheet.unregisterTitle.notCalled,
        "rerendering does not unregister the connected element"
      );

      await clearRender();

      assert.true(
        sheet.unregisterTitle.calledOnceWithExactly(title),
        "destroying the element unregisters it once"
      );
    });

    test("Header transfers its title registration when the sheet changes", async function (assert) {
      const firstSheet = createLabelSheet("first");
      const secondSheet = createLabelSheet("second");
      const sheet = tracked(firstSheet);

      await render(
        <template>
          <DSheet.Header @sheet={{sheet.value}}>
            <:title>Header title</:title>
          </DSheet.Header>
        </template>
      );

      const title = find(".d-sheet-header__title");

      assert.true(
        firstSheet.registerTitle.calledOnceWithExactly(title),
        "the initial sheet registers the Header title"
      );

      sheet.value = secondSheet;
      await rerender();

      assert.true(
        firstSheet.unregisterTitle.calledOnceWithExactly(title),
        "the replaced sheet unregisters the Header title"
      );
      assert.true(
        secondSheet.registerTitle.calledOnceWithExactly(title),
        "the replacement sheet registers the Header title"
      );
      assert
        .dom(title)
        .hasAttribute("id", "second-title", "the Header title ID updates");

      await clearRender();

      assert.true(
        secondSheet.unregisterTitle.calledOnceWithExactly(title),
        "the current sheet unregisters the Header title on teardown"
      );
    });

    test("only an omitted action receives Trigger's present default", async function (assert) {
      const sheet = {
        role: "dialog",
      };

      await render(
        <template>
          <DSheet.Trigger class="default-action" @sheet={{sheet}}>
            Default action
          </DSheet.Trigger>
          <DSheet.Trigger class="null-action" @action={{null}} @sheet={{sheet}}>
            Null action
          </DSheet.Trigger>
        </template>
      );

      assert
        .dom(".default-action")
        .hasAttribute(
          "aria-haspopup",
          "dialog",
          "an omitted action defaults to present"
        );
      assert
        .dom(".null-action")
        .doesNotHaveAttribute(
          "aria-haspopup",
          "an explicit null action is not reinterpreted as present"
        );
      assert
        .dom(".null-action")
        .doesNotHaveAttribute(
          "aria-expanded",
          "an explicit null action does not expose presentation state"
        );
    });

    test("Trigger does not present for an unsupported action", async function (assert) {
      const sheet = { requestPresent: sinon.spy() };

      await render(
        <template>
          <DSheet.Trigger
            class="unsupported-action"
            @action="unsupported"
            @sheet={{sheet}}
          >
            Unsupported action
          </DSheet.Trigger>
        </template>
      );

      await click(".unsupported-action");

      assert.true(
        sheet.requestPresent.notCalled,
        "an unsupported action is not treated as present"
      );
    });

    test("Trigger treats a null step detent as absent", async function (assert) {
      const sheet = {
        stepDown: sinon.spy(),
        stepToDetent: sinon.spy(),
      };
      const stepAction = { type: "step", direction: "down", detent: null };

      await render(
        <template>
          <DSheet.Trigger
            class="null-detent-step-action"
            @action={{stepAction}}
            @sheet={{sheet}}
          >
            Step down
          </DSheet.Trigger>
        </template>
      );

      await click(".null-detent-step-action");

      assert.true(
        sheet.stepDown.calledOnce,
        "the direction selects the next detent"
      );
      assert.false(
        sheet.stepToDetent.called,
        "null is not treated as an explicit detent"
      );
    });

    test("only an omitted swipeable value receives Backdrop's true default", async function (assert) {
      const swipeableValues = [];
      const sheet = {
        registerBackdrop: (_element, swipeable) =>
          swipeableValues.push(swipeable),
        registerTravelAnimation: () => () => {},
        unregisterBackdrop: () => {},
      };

      await render(
        <template>
          <DSheet.Backdrop @sheet={{sheet}} />
          <DSheet.Backdrop @sheet={{sheet}} @swipeable={{null}} />
        </template>
      );

      assert.deepEqual(
        swipeableValues,
        [true, null],
        "explicit null is preserved instead of receiving the default"
      );
    });

    test("Backdrop reserves theme-color dimming for the auto mode", async function (assert) {
      const themeColorManager = this.owner.lookup(
        "service:theme-color-manager"
      );
      const captureUnderlyingColor = sinon
        .stub(themeColorManager, "getAndStoreUnderlyingThemeColorAsRGBArray")
        .returns(false);
      const sheet = {
        registerBackdrop: () => {},
        registerTravelAnimation: () => () => {},
        state: { longRunning: { isActive: true } },
        unregisterBackdrop: () => {},
      };

      await render(
        <template>
          <DSheet.Backdrop @sheet={{sheet}} @themeColorDimming={{true}} />
        </template>
      );

      assert.false(
        captureUnderlyingColor.called,
        "an unsupported true value does not force theme-color dimming"
      );
    });
  }
);
