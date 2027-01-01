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
  let retainedSheet;
  let originalGutter;

  hooks.beforeEach(function () {
    lockingSheet = { id: "modal", inertOutside: true };
    originalGutter = document.documentElement.style.scrollbarGutter;
    registry = this.owner.lookup("service:sheet-registry");
    fixedElement = document.createElement("div");
    fixedElement.setAttribute("data-d-sheet", "view");
    document.body.append(fixedElement);
    retainedSheet = { id: "retained", inertOutside: false, view: fixedElement };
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

  function setScrollbarGutter(gutter, horizontalHeight = 12) {
    const root = document.documentElement;
    root.style.scrollbarGutter = gutter;
    sinon.stub(root, "clientWidth").get(() => window.innerWidth - 14);
    sinon
      .stub(root, "clientHeight")
      .get(() => window.innerHeight - horizontalHeight);
  }

  function bodyStyles() {
    const { overflow, paddingRight, paddingBottom } = document.body.style;
    return { overflow, paddingRight, paddingBottom };
  }

  function compensation() {
    const { style } = fixedElement;
    return {
      x: style.getPropertyValue("--x-collapsed-scrollbar-thickness"),
      y: style.getPropertyValue("--y-collapsed-scrollbar-thickness"),
    };
  }

  test("keeps body padding when the scrollbar gutter is stable", function (assert) {
    setScrollbarGutter("stable", 0);
    document.body.style.paddingRight = "7px";
    document.body.style.paddingBottom = "9px";

    registry.register(lockingSheet);

    assert.deepEqual(
      bodyStyles(),
      { overflow: "hidden", paddingRight: "7px", paddingBottom: "9px" },
      "neither axis needs extra padding"
    );
    assert.deepEqual(
      compensation(),
      { x: "0px", y: "0px" },
      "the reserved gutter stays in place"
    );
  });

  test("compensates for collapsed scrollbars while locked", function (assert) {
    setScrollbarGutter("auto");
    registry.register(lockingSheet);

    assert.deepEqual(
      bodyStyles(),
      { overflow: "hidden", paddingRight: "14px", paddingBottom: "12px" },
      "body padding replaces the collapsed scrollbars"
    );
    assert.deepEqual(
      compensation(),
      { x: "14px", y: "12px" },
      "fixed elements receive both offsets"
    );

    registry.unregister(lockingSheet);

    assert.deepEqual(
      bodyStyles(),
      { overflow: "", paddingRight: "", paddingBottom: "" },
      "unlocking restores the original body styles"
    );
    assert.deepEqual(
      compensation(),
      { x: "", y: "" },
      "unlocking clears both offsets"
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
      "padding-bottom": "8px",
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
    assert.deepEqual(
      bodyStyles(),
      { overflow: "hidden", paddingRight: "21px", paddingBottom: "20px" },
      "scrollbar compensation adds to existing padding"
    );
    assert.deepEqual(
      compensation(),
      { x: "14px", y: "12px" },
      "fixed elements only receive the scrollbar sizes"
    );
    registry.unregister(lockingSheet);

    assertImportantStyles(assert, document.body, body);
    assertImportantStyles(assert, fixedElement, sheet);
  });

  test("releasing a lock restores each overflow axis independently", function (assert) {
    const { style } = document.body;
    style.setProperty("overflow-x", "clip", "important");

    registry.register(lockingSheet);
    assert.strictEqual(style.overflow, "hidden");
    style.overflowY = "scroll";
    registry.unregister(lockingSheet);

    assertImportantStyles(assert, document.body, { "overflow-x": "clip" });
    assert.strictEqual(
      style.overflowY,
      "scroll",
      "the newer vertical style survives"
    );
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
    const controller = { id: "late-view", inertOutside: true };

    fixedElement.remove();
    registry.register(controller);

    fixedElement = document.createElement("div");
    fixedElement.setAttribute("data-d-sheet", "view");
    document.body.append(fixedElement);
    registry.viewRegistered(controller, fixedElement);

    assert.deepEqual(
      compensation(),
      { x: "14px", y: "12px" },
      "the late view receives both offsets"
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

  test("a closed view prevents focus without rewriting controls' tab order", function (assert) {
    const link = document.createElement("a");
    link.href = "#target";
    link.tabIndex = 3;
    fixedElement.append(link);

    registry.register(retainedSheet);
    registry.unregister(retainedSheet);

    assert.true(fixedElement.inert);
    assert.dom(fixedElement).hasAttribute("aria-hidden", "true");
    link.focus();
    assert.dom(link).isNotFocused();

    const button = document.createElement("button");
    fixedElement.append(button);
    button.focus();
    assert.dom(button).isNotFocused("new controls stay inactive");

    fixedElement.after(link);
    assert.strictEqual(link.tabIndex, 3, "a moved control keeps its tab index");
    link.remove();

    registry.register(retainedSheet);
    assert.false(fixedElement.inert);
    assert.dom(fixedElement).doesNotHaveAttribute("aria-hidden");
    button.focus();
    assert.dom(button).isFocused();
    registry.unregister(retainedSheet);
  });

  test("a retained view stays inert when a covering modal closes", function (assert) {
    const modal = document.createElement("div");
    fixedElement.after(modal);
    lockingSheet.view = modal;
    registry.register(retainedSheet);
    registry.register(lockingSheet);
    registry.sheetLayerStore.flushInertOutside();
    assert.true(fixedElement.inert, "the modal covers the view");

    registry.unregister(retainedSheet);
    registry.unregister(lockingSheet);
    registry.sheetLayerStore.flushInertOutside();
    assert.true(
      fixedElement.inert,
      "the closed view still owns the restriction"
    );
    modal.remove();

    registry.register(retainedSheet);
    assert.false(fixedElement.inert, "reopening releases the last restriction");
    registry.unregister(retainedSheet);
  });

  test("reactivation preserves existing accessibility attributes", function (assert) {
    fixedElement.inert = true;
    fixedElement.ariaHidden = "false";

    registry.register(retainedSheet);
    registry.unregister(retainedSheet);
    registry.register(retainedSheet);

    assert.true(fixedElement.inert);
    assert.dom(fixedElement).hasAttribute("aria-hidden", "false");
    registry.unregister(retainedSheet);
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
    assert.false(
      registry.unregister(original),
      "a displaced controller cannot release the layer"
    );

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

    assert.true(
      registry.unregister(replacement),
      "the current controller releases the layer"
    );
    assert.false(
      registry.unregister(replacement),
      "the layer can only be released once"
    );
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

  test("scroll enforcement resumes 50ms after the last resize", function (assert) {
    const scrollTo = sinon.stub(window, "scrollTo");
    const clock = sinon.useFakeTimers({ toFake: ["performance"] });

    registry.register(lockingSheet);
    window.dispatchEvent(new Event("resize"));
    clock.tick(40);
    window.dispatchEvent(new Event("resize"));
    clock.tick(49);
    window.dispatchEvent(new Event("scroll"));

    assert.false(
      scrollTo.called,
      "scroll enforcement pauses during the resize"
    );

    clock.tick(1);
    window.dispatchEvent(new Event("scroll"));
    assert.true(scrollTo.calledOnceWithExactly(window.scrollX, window.scrollY));
  });

  test("re-enables scroll enforcement after closing during resize", function (assert) {
    const scrollTo = sinon.stub(window, "scrollTo");
    registry.register(lockingSheet);
    window.dispatchEvent(new Event("resize"));
    registry.unregister(lockingSheet);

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
    document.body.style.setProperty("overflow", "auto", "important");
    document.body.style.setProperty("padding-right", "5px", "important");
    fixedElement.style.setProperty(
      "--x-collapsed-scrollbar-thickness",
      "7px",
      "important"
    );

    registry.register(lockingSheet);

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
    window.dispatchEvent(new Event("scroll"));

    assert.false(scrollTo.called, "destruction removes the scroll listener");
  });
});
