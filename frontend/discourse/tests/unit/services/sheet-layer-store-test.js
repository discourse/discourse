import { run } from "@ember/runloop";
import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

module("Unit | Service | sheet-layer-store", function (hooks) {
  setupTest(hooks);

  let store;
  let fixture;

  hooks.beforeEach(function () {
    store = this.owner.lookup("service:sheet-layer-store");
    fixture = document.querySelector("#qunit-fixture");
  });

  function registerDialog(id, options) {
    const sheet = {
      id,
      canAcceptDismissRequest: true,
      executeAutoFocusOnPresent: sinon.spy(),
      role: "dialog",
      requestDismiss: sinon.spy(),
      ...options,
    };
    store.registerSheet(sheet);
    return sheet;
  }

  function pressEscape() {
    const event = new KeyboardEvent("keydown", {
      key: "Escape",
      cancelable: true,
    });
    store.consumeEscapeKey(event);
    return event;
  }

  test("stale cleanup cannot unregister a replacement Root", function (assert) {
    const originalRoot = {};
    const replacementRoot = {};

    store.registerRoot("shared-sheet", originalRoot);
    store.registerRoot("shared-sheet", replacementRoot);
    store.unregisterRoot("shared-sheet", originalRoot);

    assert.strictEqual(
      store.getRootByComponentId("shared-sheet"),
      replacementRoot,
      "registration cleanup is scoped to its owning Root"
    );

    store.unregisterRoot("shared-sheet", replacementRoot);
  });

  test("stale cleanup cannot unregister a replacement controller", function (assert) {
    const originalController = { id: "shared-controller" };
    const replacementController = { id: "shared-controller" };

    store.registerSheet(originalController);
    store.registerSheet(replacementController);
    store.unregisterSheet(originalController);

    assert.false(
      store.hasSheet(originalController),
      "the stale controller no longer owns the registration"
    );
    assert.true(
      store.hasSheet(replacementController),
      "the replacement keeps its registration"
    );

    store.unregisterSheet(replacementController);
  });

  test("finds the nearest active sheet containing a nested Root", function (assert) {
    const parentView = document.createElement("div");
    const childRoot = document.createElement("div");
    const parent = { id: "parent", view: parentView };
    const child = { id: "child", rootElement: childRoot };

    parentView.append(childRoot);
    fixture.append(parentView);
    store.registerSheet(parent);
    store.registerSheet(child);

    assert.strictEqual(
      store.findContainingSheet(childRoot, child),
      parent,
      "the child resolves its containing parent instead of itself"
    );

    store.unregisterSheet(child);
    store.unregisterSheet(parent);
  });

  test("Escape applies all changes made by the sheet handler", function (assert) {
    const sheet = registerDialog("escape", {
      onEscapeKeyDown(event) {
        event.changeDefault({ dismiss: false });
        event.changeDefault({ nativePreventDefault: false });
      },
    });

    const event = pressEscape();

    assert.false(sheet.requestDismiss.called, "the sheet stays open");
    assert.false(
      event.defaultPrevented,
      "the browser keeps its default behavior"
    );
  });

  test("outside clicks include the backdrop and empty scroll container", function (assert) {
    const outside = document.createElement("div");
    const view = document.createElement("div");
    const scrollContainer = document.createElement("div");
    const scrollContent = document.createElement("div");
    const backdrop = document.createElement("div");
    const viewSibling = document.createElement("button");
    scrollContainer.append(scrollContent);
    view.append(scrollContainer, backdrop, viewSibling);
    fixture.append(outside, view);
    const sheet = registerDialog("click-boundaries", {
      backdrop,
      scrollContainer,
      view,
    });

    store.consumeClickOutside({ target: viewSibling });
    store.consumeClickOutside({ target: scrollContent });
    assert.false(
      sheet.requestDismiss.called,
      "clicks inside the view keep the sheet open"
    );

    for (const [label, target] of Object.entries({
      scrollContainer,
      backdrop,
      outside,
    })) {
      store.consumeClickOutside({ target });
      assert.true(
        sheet.requestDismiss.calledOnce,
        `clicking ${label} dismisses the sheet`
      );
      sheet.requestDismiss.resetHistory();
    }
  });

  test("a body click only dismisses when the pointer started on the body", function (assert) {
    const view = document.createElement("div");
    fixture.append(view);
    const sheet = registerDialog("body-click", { view });

    view.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true }));
    document.body.click();
    assert.false(
      sheet.requestDismiss.called,
      "a drag out of the sheet is ignored"
    );

    document.body.dispatchEvent(
      new PointerEvent("pointerdown", { bubbles: true })
    );
    document.body.click();
    document.body.click();
    assert.true(
      sheet.requestDismiss.calledOnce,
      "the pointer down only applies to the next click"
    );
  });

  test("an alert dialog shields the sheet below from Escape and outside clicks", function (assert) {
    const outside = document.createElement("button");
    const view = document.createElement("div");
    fixture.append(outside, view);
    const underlying = registerDialog("underlying", { view });
    const alert = registerDialog("alert", { role: "alertdialog", view });

    const event = pressEscape();
    store.consumeClickOutside({ target: outside });

    assert.true(event.defaultPrevented, "the alert consumes Escape");
    assert.false(
      alert.requestDismiss.called,
      "the alert requires an explicit action"
    );
    assert.false(
      underlying.requestDismiss.called,
      "neither event dismisses the underlying sheet"
    );
  });

  test("an outside click can pass through a sheet without dismissing it", function (assert) {
    const outside = document.createElement("button");
    const view = document.createElement("div");
    fixture.append(outside, view);
    const underlying = registerDialog("underlying", { view });
    const top = registerDialog("top", {
      view,
      onClickOutside: { dismiss: false, stopOverlayPropagation: false },
    });

    outside.click();

    assert.false(top.requestDismiss.called, "the top sheet stays open");
    assert.true(
      underlying.requestDismiss.calledOnce,
      "the click reaches the underlying sheet"
    );
  });

  function setupDismissFocus() {
    const trigger = document.createElement("button");
    const view = document.createElement("div");
    const inside = document.createElement("button");

    view.append(inside);
    fixture.append(trigger, view);
    store.setLayerFocusedLastBeforeShowing("focus-sheet", trigger);
    inside.focus();
    store.captureLayerFocusWasInsideOnClose("focus-sheet", view);

    return { view, inside, trigger };
  }

  test("dismissal returns focus to the trigger if the focused control was removed", function (assert) {
    const { view, inside, trigger } = setupDismissFocus();
    inside.remove();

    store.executeLayerDismissAutoFocus({
      sheetId: "focus-sheet",
      viewElement: view,
    });

    assert.dom(trigger).isFocused();
  });

  test("dismiss autofocus preserves newer connected outside focus", function (assert) {
    const { view } = setupDismissFocus();
    const outside = document.createElement("button");
    const onDismissAutoFocus = sinon.spy();
    fixture.append(outside);
    outside.focus();

    store.executeLayerDismissAutoFocus({
      onDismissAutoFocus,
      sheetId: "focus-sheet",
      viewElement: view,
    });

    assert.dom(outside).isFocused("dismissal preserves newer focus");
    assert.false(onDismissAutoFocus.called, "focus has already moved outside");
  });

  test("a dismiss handler can move focus to a different control", function (assert) {
    const { view } = setupDismissFocus();
    const next = document.createElement("button");
    fixture.append(next);

    store.executeLayerDismissAutoFocus({
      sheetId: "focus-sheet",
      viewElement: view,
      onDismissAutoFocus(event) {
        event.changeDefault({ focus: false });
        next.focus();
      },
    });

    assert.dom(next).isFocused();
  });

  test("setting focus to null skips focus restoration on dismissal", function (assert) {
    const { view, inside } = setupDismissFocus();

    store.executeLayerDismissAutoFocus({
      onDismissAutoFocus: { focus: null },
      sheetId: "focus-sheet",
      viewElement: view,
    });

    assert
      .dom(inside)
      .isFocused("an explicit null focus option leaves focus in place");
  });

  test("null Escape options override the default behavior", function (assert) {
    const underlying = registerDialog("underlying-sheet", {
      onEscapeKeyDown: { nativePreventDefault: false },
    });
    const top = registerDialog("top-sheet", {
      onEscapeKeyDown: {
        dismiss: null,
        nativePreventDefault: null,
        stopOverlayPropagation: null,
      },
    });

    const event = pressEscape();

    assert.false(top.requestDismiss.called, "null skips the top dismissal");
    assert.true(
      underlying.requestDismiss.calledOnce,
      "Escape reaches the underlying sheet"
    );
    assert.false(
      event.defaultPrevented,
      "the native Escape behavior is preserved"
    );
  });

  module("modal layers", function (modalHooks) {
    let view;
    let sheet;

    modalHooks.beforeEach(function () {
      view = document.createElement("div");
      fixture.append(view);
      sheet = registerDialog("modal", { view, inertOutside: true });
    });

    function dismiss() {
      store.unregisterSheet(sheet);
      store.flushInertOutside();
    }

    modalHooks.afterEach(dismiss);

    test("a focus recovery request is consumed once, even when flushed early", function (assert) {
      sheet.executeAutoFocusOnPresent = () => assert.step("recover");

      run(() => {
        store.recalculateInertOutside({ recoverFocus: true });
        store.recalculateInertOutside();
        store.flushInertOutside();
        assert.verifySteps(
          ["recover"],
          "a view refresh preserves pending focus recovery"
        );
      });
      assert.verifySteps([], "the scheduled callback was cancelled");

      run(() => {
        store.recalculateInertOutside({ recoverFocus: true });
        store.recalculateInertOutside();
      });
      store.flushInertOutside();
      assert.verifySteps(["recover"], "a finished request is not replayed");
    });

    test("cleanup cancels a pending focus recovery", function (assert) {
      const outside = document.createElement("button");
      view.before(outside);
      store.flushInertOutside();
      assert.true(outside.inert, "the modal initially covers the button");

      run(() => {
        store.recalculateInertOutside({ recoverFocus: true });
        store.cleanupInert();
      });

      assert.false(outside.inert, "the button stays interactive after render");
      assert.false(sheet.executeAutoFocusOnPresent.called, "focus stays put");
    });

    test("a replacement sheet does not inherit pending focus recovery", function (assert) {
      run(() => {
        store.recalculateInertOutside({ recoverFocus: true });
        sheet = registerDialog(sheet.id, {
          view,
          inertOutside: true,
        });
        store.recalculateInertOutside();
      });

      assert.false(sheet.executeAutoFocusOnPresent.called);
    });

    test("a popup is interactive only while stacked above the sheet", async function (assert) {
      const popup = document.createElement("button");
      document.body.append(popup);
      try {
        store.flushInertOutside();
        assert.false(popup.inert, "a later popup is interactive");
        popup.click();
        assert.false(
          sheet.requestDismiss.called,
          "the popup can receive clicks"
        );

        document.body.prepend(popup);
        await settled();
        assert.true(
          popup.inert,
          "moving the popup behind the sheet makes it inert"
        );
      } finally {
        popup.remove();
      }
    });

    test("popup interactivity follows the sheet between existing hosts", async function (assert) {
      const popup = document.createElement("button");
      const host = document.createElement("div");
      document.body.append(popup, host);

      try {
        store.flushInertOutside();
        assert.false(popup.inert, "the popup starts above the sheet");

        host.append(view);
        await settled();
        assert.true(popup.inert, "the sheet now covers the popup");

        fixture.append(view);
        await settled();
        assert.false(popup.inert, "the popup is above the sheet again");
        popup.click();
        assert.false(sheet.requestDismiss.called, "the popup owns the click");
      } finally {
        popup.remove();
        host.remove();
      }
    });

    test("flushing a registered layer also protects a newly inserted popup", async function (assert) {
      const layer = document.createElement("div");
      const popup = document.createElement("button");
      view.before(layer);
      store.flushInertOutside();

      try {
        document.body.append(popup);
        store.registerAutomaticLayerElement(layer);
        store.flushInertOutside();
        await settled();

        assert.false(popup.inert, "both layers can receive focus");
        popup.click();
        assert.false(sheet.requestDismiss.called, "the popup owns the click");
      } finally {
        store.unregisterAutomaticLayerElement(layer);
        popup.remove();
      }
    });

    test("tabbing from a reinserted popup still wraps into the sheet", async function (assert) {
      const control = document.createElement("button");
      view.append(control);
      const popup = document.createElement("button");
      document.body.append(popup);

      try {
        store.flushInertOutside();
        document.body.append(popup);
        await settled();

        popup.focus();
        popup.nextElementSibling.focus();
        assert.dom(control).isFocused();
      } finally {
        popup.remove();
      }
    });

    test("reverse tabbing from a sheet follows the current popup order", async function (assert) {
      const control = document.createElement("button");
      view.append(control);
      const first = document.createElement("button");
      const second = document.createElement("button");
      document.body.append(first, second);

      try {
        store.flushInertOutside();
        control.focus();
        view.previousElementSibling.focus();
        assert.dom(second).isFocused("Shift+Tab wraps to the last popup");

        document.body.append(first);
        await settled();
        control.focus();
        view.previousElementSibling.focus();
        assert.dom(first).isFocused("Shift+Tab reaches the new last popup");
      } finally {
        first.remove();
        second.remove();
      }
    });

    test("a moved control is inert only while outside the active sheet", async function (assert) {
      const control = document.createElement("button");
      const disabled = document.createElement("button");
      disabled.inert = true;
      view.before(control, disabled);
      store.flushInertOutside();
      assert.true(control.inert, "the outside control starts inert");

      view.append(control, disabled);
      await settled();
      assert.false(
        control.inert,
        "the control is interactive inside the sheet"
      );
      assert.true(disabled.inert, "the sheet preserves pre-existing inert");

      view.before(control);
      await settled();
      assert.true(control.inert, "moving it back outside makes it inert");

      fixture.prepend(control);
      await settled();

      dismiss();
      assert.false(
        control.inert,
        "the moved control is interactive after dismissal"
      );
    });

    test("live regions stay available when added to a background container", async function (assert) {
      const host = document.createElement("div");
      const button = document.createElement("button");
      const status = document.createElement("div");
      status.setAttribute("aria-live", "polite");
      host.append(button);
      view.before(host);
      store.flushInertOutside();
      assert.true(host.inert);
      const guard = view.previousElementSibling;

      host.append(status);
      await settled();
      assert.strictEqual(
        status.closest("[inert]"),
        null,
        "announcements are exposed"
      );
      assert.true(button.inert, "other background controls stay inert");

      status.removeAttribute("aria-live");
      await settled();
      assert.true(host.inert, "the region is no longer live");

      status.dataset.liveAnnouncer = "true";
      await settled();
      assert.strictEqual(
        status.closest("[inert]"),
        null,
        "announcers are exposed"
      );

      status.remove();
      await settled();
      assert.true(host.inert, "the background container is inert again");
      assert.strictEqual(
        view.previousElementSibling,
        guard,
        "focus guards stay in place"
      );
    });

    test("reuses inert containment until the protected roots change", function (assert) {
      const inertElement = document.createElement("div");
      const layerHost = document.createElement("div");
      const automaticLayer = document.createElement("div");
      const mutations = new MutationObserver(() => {});
      mutations.observe(inertElement, { attributeFilter: ["inert"] });

      function assertStable() {
        const before = view.previousElementSibling;
        const after = view.nextElementSibling;
        store.flushInertOutside();

        assert.strictEqual(
          view.previousElementSibling,
          before,
          "the preceding guard is reused"
        );
        assert.strictEqual(
          view.nextElementSibling,
          after,
          "the following guard is reused"
        );
        assert.strictEqual(
          mutations.takeRecords().length,
          0,
          "unchanged roots leave inert untouched"
        );
      }

      layerHost.append(automaticLayer);
      view.before(inertElement, layerHost);

      try {
        store.flushInertOutside();
        const guard = view.previousElementSibling;
        assert
          .dom(guard)
          .hasAttribute(
            "data-d-sheet",
            "focus-guard",
            "focus containment is installed"
          );
        assert.true(inertElement.inert, "the outside element is inert");
        assert.strictEqual(
          mutations.takeRecords().length,
          1,
          "inert is set once"
        );
        assertStable();

        store.registerAutomaticLayerElement(automaticLayer);
        store.flushInertOutside();

        assert.notStrictEqual(
          view.previousElementSibling,
          guard,
          "a new protected root rebuilds the guards"
        );
        assert.false(guard.isConnected, "the previous guard is removed");
        assert.strictEqual(
          mutations.takeRecords().length,
          2,
          "the rebuild restores and reapplies inert once"
        );
        assertStable();
      } finally {
        mutations.disconnect();
        store.unregisterAutomaticLayerElement(automaticLayer);
      }
    });
  });
});
