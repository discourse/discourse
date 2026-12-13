import { run } from "@ember/runloop";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import FocusManagement from "discourse/float-kit/components/d-sheet/focus-management";

module("Unit | Service | sheet-registry", function (hooks) {
  setupTest(hooks);

  let fixedElement;
  let registry;
  let lockingSheet;
  let originalGutter;

  hooks.beforeEach(function () {
    lockingSheet = { id: "modal", inertOutside: true };
    originalGutter = document.documentElement.style.scrollbarGutter;
    registry = this.owner.lookup("service:sheet-registry");
    fixedElement = document.createElement("div");
    fixedElement.setAttribute("data-d-sheet", "view");
    document.body.append(fixedElement);
  });

  hooks.afterEach(function () {
    if (!registry.isDestroying) {
      registry.unregister(lockingSheet);
    }

    fixedElement.remove();
    document.documentElement.style.scrollbarGutter = originalGutter;
    document.body.style.removeProperty("overflow");
    document.body.style.removeProperty("padding-right");
    document.body.style.removeProperty("padding-bottom");
    sinon.restore();
  });

  function setScrollbarGutter(gutter) {
    document.documentElement.style.scrollbarGutter = gutter;
    sinon
      .stub(document.documentElement, "clientWidth")
      .get(() => window.innerWidth - 14);
  }

  test("keeps the existing body padding when the scrollbar gutter is stable", function (assert) {
    setScrollbarGutter("stable");
    document.body.style.paddingRight = "7px";

    registry.register(lockingSheet);

    assert.strictEqual(
      document.body.style.paddingRight,
      "7px",
      "the reserved gutter needs no extra padding"
    );
    assert.strictEqual(
      fixedElement.style.getPropertyValue("--x-collapsed-scrollbar-thickness"),
      "0px",
      "the sheet does not compensate for a scrollbar that retains its space"
    );
  });

  test("compensates for collapsed scrollbars while locked", function (assert) {
    setScrollbarGutter("auto");
    const xScrollbarThickness = "14px";
    const yScrollbarThickness = `${
      window.innerHeight - document.documentElement.clientHeight
    }px`;

    registry.register(lockingSheet);

    assert.strictEqual(
      document.body.style.getPropertyValue("overflow"),
      "hidden",
      "body scrolling is disabled"
    );
    assert.strictEqual(
      document.body.style.getPropertyValue("padding-right"),
      xScrollbarThickness,
      "the body compensates for the collapsed vertical scrollbar"
    );
    assert.strictEqual(
      document.body.style.getPropertyValue("padding-bottom"),
      yScrollbarThickness,
      "the body compensates for the collapsed horizontal scrollbar"
    );
    assert.strictEqual(
      fixedElement.style.getPropertyValue("--x-collapsed-scrollbar-thickness"),
      xScrollbarThickness,
      "fixed sheet elements receive the horizontal compensation"
    );
    assert.strictEqual(
      fixedElement.style.getPropertyValue("--y-collapsed-scrollbar-thickness"),
      yScrollbarThickness,
      "fixed sheet elements receive the vertical compensation"
    );

    registry.unregister(lockingSheet);

    assert.strictEqual(
      document.body.style.getPropertyValue("overflow"),
      "",
      "body scrolling is restored"
    );
    assert.strictEqual(
      document.body.style.getPropertyValue("padding-right"),
      "",
      "the body horizontal compensation is removed"
    );
    assert.strictEqual(
      document.body.style.getPropertyValue("padding-bottom"),
      "",
      "the body vertical compensation is removed"
    );
    assert.strictEqual(
      fixedElement.style.getPropertyValue("--x-collapsed-scrollbar-thickness"),
      "",
      "the fixed-element horizontal compensation is removed"
    );
    assert.strictEqual(
      fixedElement.style.getPropertyValue("--y-collapsed-scrollbar-thickness"),
      "",
      "the fixed-element vertical compensation is removed"
    );
  });

  function assertImportantStyles(assert, element, expected) {
    for (const [property, value] of Object.entries(expected)) {
      assert.strictEqual(
        element.style.getPropertyValue(property),
        value,
        property
      );
      assert.strictEqual(
        element.style.getPropertyPriority(property),
        "important",
        `${property} retains its priority`
      );
    }
  }

  test("restores preexisting scroll-lock styles and priorities", function (assert) {
    setScrollbarGutter("auto");
    const body = {
      overflow: "auto",
      "padding-right": "7px",
      "padding-bottom": "9px",
    };
    const sheet = {
      "--x-collapsed-scrollbar-thickness": "11px",
      "--y-collapsed-scrollbar-thickness": "13px",
    };
    for (const [property, value] of Object.entries(body)) {
      document.body.style.setProperty(property, value, "important");
    }
    for (const [property, value] of Object.entries(sheet)) {
      fixedElement.style.setProperty(property, value, "important");
    }

    registry.register(lockingSheet);
    registry.unregister(lockingSheet);

    assertImportantStyles(assert, document.body, body);
    assertImportantStyles(assert, fixedElement, sheet);
  });

  test("preserves consumer style changes made while locked", function (assert) {
    setScrollbarGutter("auto");
    registry.register(lockingSheet);

    document.body.style.setProperty("overflow", "scroll", "important");
    document.body.style.setProperty("padding-right", "17px", "important");
    fixedElement.style.setProperty(
      "--x-collapsed-scrollbar-thickness",
      "19px",
      "important"
    );
    registry.unregister(lockingSheet);

    assertImportantStyles(assert, document.body, {
      overflow: "scroll",
      "padding-right": "17px",
    });
    assertImportantStyles(assert, fixedElement, {
      "--x-collapsed-scrollbar-thickness": "19px",
    });
    assert.strictEqual(
      document.body.style.paddingBottom,
      "",
      "untouched body padding is removed"
    );
    assert.strictEqual(
      fixedElement.style.getPropertyValue("--y-collapsed-scrollbar-thickness"),
      "",
      "untouched vertical compensation is removed"
    );

    registry.register(lockingSheet);
    registry.unregister(lockingSheet);

    assertImportantStyles(assert, document.body, { "padding-right": "17px" });
    assertImportantStyles(assert, fixedElement, {
      "--x-collapsed-scrollbar-thickness": "19px",
    });
  });

  test("compensates a view registered after locking", function (assert) {
    setScrollbarGutter("auto");
    const xScrollbarThickness = "14px";
    const yScrollbarThickness = `${
      window.innerHeight - document.documentElement.clientHeight
    }px`;

    const controller = { id: "late-view", inertOutside: true };

    fixedElement.remove();
    registry.register(controller);

    fixedElement = document.createElement("div");
    fixedElement.setAttribute("data-d-sheet", "view");
    document.body.append(fixedElement);
    registry.viewRegistered(controller, fixedElement);

    assert.strictEqual(
      fixedElement.style.getPropertyValue("--x-collapsed-scrollbar-thickness"),
      xScrollbarThickness,
      "the late view receives the active horizontal compensation"
    );
    assert.strictEqual(
      fixedElement.style.getPropertyValue("--y-collapsed-scrollbar-thickness"),
      yScrollbarThickness,
      "the late view receives the active vertical compensation"
    );
    assert.strictEqual(
      fixedElement.getAttribute("aria-modal"),
      "true",
      "the late view immediately receives its modal semantics"
    );

    registry.unregister(controller);
  });

  test("a rendered inactive view is not exposed as modal", function (assert) {
    const controller = { id: "inactive-view", inertOutside: true };

    registry.register(lockingSheet);
    fixedElement.setAttribute("aria-modal", "true");
    registry.viewRegistered(controller, fixedElement);

    assert.false(
      fixedElement.hasAttribute("aria-modal"),
      "only registered sheet layers receive modal semantics"
    );
    assert.notStrictEqual(
      fixedElement.style.getPropertyValue("--x-collapsed-scrollbar-thickness"),
      "",
      "global scrollbar compensation still reaches the rendered view"
    );
  });

  test("a removed View is hidden from accessibility until reactivated", function (assert) {
    const button = document.createElement("button");
    const link = document.createElement("a");
    link.href = "#target";
    link.tabIndex = 3;
    fixedElement.append(button, link);

    const controller = {
      id: "reactivated-view",
      inertOutside: false,
      view: fixedElement,
    };

    registry.register(controller);
    registry.unregister(controller);

    assert.strictEqual(
      fixedElement.getAttribute("aria-hidden"),
      "true",
      "the pending View is hidden from assistive technology"
    );
    assert.strictEqual(
      button.getAttribute("tabindex"),
      "-1",
      "a natively tabbable descendant is removed from the tab order"
    );
    assert.strictEqual(
      link.getAttribute("tabindex"),
      "-1",
      "an explicit positive tab index is removed from the tab order"
    );

    registry.register(controller);

    assert.false(
      fixedElement.hasAttribute("aria-hidden"),
      "reactivation exposes the View again"
    );
    assert.false(
      button.hasAttribute("tabindex"),
      "reactivation restores the native tab order"
    );
    assert.strictEqual(
      link.getAttribute("tabindex"),
      "3",
      "reactivation restores an explicit tab index"
    );

    registry.unregister(controller);
  });

  test("enabling inert outside recovers focus through present autofocus", function (assert) {
    const outside = document.createElement("button");
    const inside = document.createElement("button");
    const onPresentAutoFocus = sinon.spy();
    const controller = {
      canAcceptDismissRequest: true,
      id: "dynamic-inert-view",
      inertOutside: false,
      onPresentAutoFocus,
      sheetRegistry: registry,
      view: fixedElement,
    };
    const focusManagement = new FocusManagement(controller);
    controller.executeAutoFocusOnPresent = () => {
      focusManagement.executeAutoFocusOnPresent();
    };

    inside.style.width = "1px";
    inside.style.height = "1px";
    fixedElement.append(inside);
    document.querySelector("#qunit-fixture").append(outside);

    registry.register(controller);
    registry.sheetLayerStore.flushInertOutside();
    outside.focus();

    try {
      controller.inertOutside = true;
      registry.updateInertOutside(controller, true);
      registry.sheetLayerStore.flushInertOutside();

      assert.true(
        onPresentAutoFocus.calledOnce,
        "the dynamic modal transition runs the present focus behavior once"
      );
      assert.strictEqual(
        document.activeElement,
        inside,
        "the transition focuses the first safe target instead of the View"
      );
    } finally {
      registry.unregister(controller);
      registry.sheetLayerStore.flushInertOutside();
    }
  });

  test("initial layer registration leaves autofocus to the opening lifecycle", function (assert) {
    const executeAutoFocusOnPresent = sinon.spy();
    const controller = {
      canAcceptDismissRequest: true,
      executeAutoFocusOnPresent,
      id: "opening-inert-view",
      inertOutside: true,
      view: fixedElement,
    };

    registry.register(controller);

    try {
      registry.sheetLayerStore.flushInertOutside();

      assert.false(
        executeAutoFocusOnPresent.called,
        "registration does not duplicate the controller's opening autofocus"
      );
    } finally {
      registry.unregister(controller);
      registry.sheetLayerStore.flushInertOutside();
    }
  });

  test("only the current controller can release a sheet's scroll lock", function (assert) {
    const original = {
      id: "stable-id",
      inertOutside: true,
      view: fixedElement,
    };
    const replacement = { ...original };

    registry.register(original);
    registry.register(replacement);
    registry.unregister(original);

    assert.strictEqual(
      document.body.style.overflow,
      "hidden",
      "stale cleanup leaves scrolling locked"
    );
    assert.strictEqual(
      fixedElement.getAttribute("aria-modal"),
      "true",
      "the replacement stays modal"
    );

    registry.unregister(replacement);
    assert.strictEqual(
      document.body.style.overflow,
      "",
      "the replacement releases the only lock"
    );
  });

  test("scrolling stays locked until the last modal sheet releases it", function (assert) {
    const second = { id: "second", inertOutside: true };
    registry.register(lockingSheet);
    registry.register(second);
    registry.updateInertOutside(second, true);
    registry.unregister(lockingSheet);

    assert.strictEqual(
      document.body.style.overflow,
      "hidden",
      "the second sheet still holds the lock"
    );
    registry.updateInertOutside(second, false);
    assert.strictEqual(
      document.body.style.overflow,
      "",
      "the remaining sheet is no longer modal"
    );
    registry.unregister(second);
  });

  test("re-enables scroll enforcement after closing during resize", function (assert) {
    const scrollTo = sinon.stub(window, "scrollTo");
    const clock = sinon.useFakeTimers({
      toFake: ["setTimeout", "clearTimeout"],
    });

    registry.register(lockingSheet);
    window.dispatchEvent(new Event("resize"));
    window.dispatchEvent(new Event("scroll"));

    assert.false(
      scrollTo.called,
      "scroll enforcement pauses during the resize"
    );

    registry.unregister(lockingSheet);

    assert.strictEqual(
      clock.countTimers(),
      0,
      "closing cancels the resize timer"
    );

    const { scrollX, scrollY } = window;
    registry.register(lockingSheet);
    window.dispatchEvent(new Event("scroll"));

    assert.true(
      scrollTo.calledOnceWithExactly(scrollX, scrollY),
      "the reopened lock immediately restores the saved scroll position"
    );
  });

  test("service destruction fully releases an active scroll lock", function (assert) {
    const scrollTo = sinon.stub(window, "scrollTo");
    const clock = sinon.useFakeTimers({
      toFake: ["setTimeout", "clearTimeout"],
    });
    document.body.style.setProperty("overflow", "auto", "important");
    document.body.style.setProperty("padding-right", "5px", "important");
    fixedElement.style.setProperty(
      "--x-collapsed-scrollbar-thickness",
      "7px",
      "important"
    );

    registry.register(lockingSheet);
    window.dispatchEvent(new Event("resize"));

    run(() => registry.destroy());

    assertImportantStyles(assert, document.body, {
      overflow: "auto",
      "padding-right": "5px",
    });
    assertImportantStyles(assert, fixedElement, {
      "--x-collapsed-scrollbar-thickness": "7px",
    });
    assert.strictEqual(
      document.body.style.paddingBottom,
      "",
      "destruction removes the body padding"
    );
    assert.strictEqual(
      fixedElement.style.getPropertyValue("--y-collapsed-scrollbar-thickness"),
      "",
      "destruction removes the vertical compensation"
    );
    assert.strictEqual(
      clock.countTimers(),
      0,
      "destruction cancels the resize timer"
    );

    window.dispatchEvent(new Event("scroll"));

    assert.false(scrollTo.called, "destruction removes the scroll listener");
  });
});
