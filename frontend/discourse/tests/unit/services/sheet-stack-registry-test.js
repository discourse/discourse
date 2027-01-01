import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import StackingAdapter from "discourse/float-kit/components/d-sheet/stacking-adapter";

module("Unit | Service | sheet-stack-registry", function (hooks) {
  setupTest(hooks);

  let registry;
  let stackId;

  hooks.beforeEach(function () {
    registry = this.owner.lookup("service:sheet-stack-registry");
    stackId = registry.registerStack({ id: "stack" });
  });

  function registerSheet(id, stack = stackId, phase = "open") {
    const sheet = { id, phase, sheetStackRegistry: registry };
    sheet.stackingAdapter = new StackingAdapter(sheet);
    registry.registerSheetWithStack(stack, sheet);
    sheet.stackingAdapter.startOpening();
    return sheet;
  }

  test("preserves an existing stack when it is registered again", function (assert) {
    const sheet = registerSheet("first", stackId, "opening");
    registry.registerStackingAnimation(stackId, {
      callback: () => assert.step("animation"),
    });

    assert.strictEqual(
      registry.registerStack({ id: stackId }),
      stackId,
      "the existing stack ID is retained"
    );
    assert.strictEqual(
      registry.getTopmostSheetInStack(stackId),
      sheet,
      "the registered sheet is retained"
    );
    assert.true(registry.isAnimating(stackId), "the sheet staging is retained");

    sheet.stackingAdapter.notifyBelowSheets(1);
    assert.verifySteps(["animation"], "the animation remains registered");
  });

  test("reparents an active sheet without replacing its controller", function (assert) {
    const target = registry.registerStack({ id: "target" });
    const sourceParent = registerSheet("source-parent");
    const moving = registerSheet("moving");
    const targetParent = registerSheet("target-parent", target);

    assert.true(registry.reparentSheet(target, moving), "the sheet moves");
    assert.strictEqual(
      registry.getTopmostSheetInStack(target),
      moving,
      "the same controller is in front"
    );
    assert.strictEqual(moving.stackId, target, "the stack ID changes");
    assert.true(
      sourceParent.stackingAdapter.isFront,
      "the source is uncovered"
    );
    assert.strictEqual(
      targetParent.stackingAdapter.depth,
      1,
      "the target parent is covered"
    );
    assert.false(
      registry.isAnimating(target),
      "reparenting does not replay entry travel"
    );

    assert.false(
      registry.reparentSheet(target, moving),
      "the same target is a no-op"
    );
    assert.strictEqual(
      registry.sheetsFor(target).length,
      2,
      "there is no duplicate"
    );

    moving.stackingAdapter.release();
    assert.true(
      targetParent.stackingAdapter.isFront,
      "the target is uncovered"
    );
  });

  test("a queued open in the old stack sees the completed move", function (assert) {
    const target = registry.registerStack({ id: "target" });
    const moving = registerSheet("moving", stackId, "opening");
    registry.whenReady(stackId, () => {
      assert.step("open");
      assert.false(registry.hasMountedSheets(stackId));
      assert.strictEqual(moving.stackId, target);
      assert.strictEqual(registry.getTopmostSheetInStack(target), moving);
    });

    moving.phase = "open";
    registry.reparentSheet(target, moving);

    assert.verifySteps(["open"]);
  });

  test("reparenting keeps the newest layer in front for Escape", function (assert) {
    const layers = this.owner.lookup("service:sheet-layer-store");
    const target = registry.registerStack({ id: "target" });
    const older = registerSheet("older", target);
    const unrelated = registerSheet("unrelated");
    const moving = registerSheet("moving");
    const newer = registerSheet("newer", target);
    const sheets = [older, unrelated, moving, newer];

    for (const sheet of sheets) {
      sheet.canAcceptDismissRequest = true;
      sheet.requestDismiss = () => assert.step(sheet.id);
      layers.registerSheet(sheet);
    }

    try {
      registry.reparentSheet(target, moving);

      assert.deepEqual(
        registry.sheetsFor(target).map(({ id }) => id),
        ["older", "moving", "newer"],
        "only destination layers contribute to the insertion position"
      );
      assert.true(
        newer.stackingAdapter.isFront,
        "the Escape recipient remains eligible to close"
      );
      layers.consumeEscapeKey(new KeyboardEvent("keydown", { key: "Escape" }));
      assert.verifySteps(["newer"], "Escape targets the front sheet");
    } finally {
      for (const sheet of sheets) {
        layers.unregisterSheet(sheet);
      }
    }
  });

  test("moving a covered sheet leaves the top sheet in its original stack", function (assert) {
    const target = registry.registerStack({ id: "target" });
    const bottom = registerSheet("bottom");
    const middle = registerSheet("middle");
    const top = registerSheet("top");

    registry.reparentSheet(target, middle);

    assert.true(middle.stackingAdapter.isFront, "the moved sheet is in front");
    assert.strictEqual(
      bottom.stackingAdapter.depth,
      1,
      "one sheet remains above"
    );
    assert.deepEqual(
      top.stackingAdapter.below.map(({ id }) => id),
      [stackId, bottom.id],
      "the moved layer no longer receives stacking progress"
    );

    top.stackingAdapter.release();
    assert.true(bottom.stackingAdapter.isFront, "the source becomes uncovered");
  });

  test("reparents after the source stack has already unmounted", function (assert) {
    const target = registry.registerStack({ id: "target" });
    const moving = registerSheet("moving");

    registry.unregisterStack(stackId);

    assert.true(
      registry.reparentSheet(target, moving),
      "the new stack accepts the sheet"
    );
    assert.strictEqual(
      registry.getTopmostSheetInStack(target),
      moving,
      "the target receives the same controller"
    );
    assert.false(
      registry.hasMountedSheets(stackId),
      "the old stack stays empty"
    );
    assert.true(
      registry.hasMountedSheets(target),
      "the new stack owns the view"
    );
  });

  function testUnmount(phase, direction) {
    test(`unmounting during ${phase} uncovers the parent and releases a pending open`, function (assert) {
      const parent = registerSheet("parent");
      const child = registerSheet("child", stackId, phase);

      assert.strictEqual(
        parent.stackingAdapter.depth,
        1,
        "the parent remains covered"
      );
      assert.strictEqual(
        parent.stackingAdapter.coveredStaging,
        direction,
        "the parent follows its child"
      );
      registry.whenReady(stackId, () => assert.step("ready"));
      assert.verifySteps([], "the child is still moving");

      child.stackingAdapter.release();

      assert.true(
        parent.stackingAdapter.isFront,
        "the parent returns to the front"
      );
      assert.strictEqual(
        parent.stackingAdapter.coveredStaging,
        "none",
        "the parent is idle"
      );
      assert.verifySteps(["ready"], "the next open can proceed");
    });
  }

  testUnmount("opening", "going-down");
  testUnmount("closing", "going-up");

  test("a retained sheet leaves the active order and can reopen on top", function (assert) {
    const bottom = registerSheet("bottom");
    const middle = registerSheet("middle");
    const top = registerSheet("top");
    const depth = () =>
      [bottom, middle, top].map((sheet) => sheet.stackingAdapter.depth);

    assert.deepEqual(
      depth(),
      [2, 1, 0],
      "each active sheet has a unique depth"
    );
    assert.deepEqual(
      top.stackingAdapter.below.map(({ id }) => id),
      [stackId, bottom.id, middle.id],
      "the top sheet reaches every lower layer"
    );

    top.phase = "retained";
    top.stackingAdapter.finishClosing();
    assert.deepEqual(
      depth(),
      [1, 0, -1],
      "the exited sheet stops covering its parent"
    );
    assert.strictEqual(
      registry.getTopmostSheetInStack(stackId),
      middle,
      "the active parent is the new top before unmount"
    );

    const next = registerSheet("next");
    top.phase = "mounting";
    top.stackingAdapter.startOpening();
    assert.deepEqual(
      depth(),
      [3, 2, 0],
      "the reopened sheet moves to the front"
    );
    assert.strictEqual(
      next.stackingAdapter.depth,
      1,
      "the intervening sheet is covered once"
    );
  });

  test("clears persisted stack outlet styles only when ownership ends", function (assert) {
    const sheet = registerSheet("first");
    registry.registerStackingAnimation(stackId, {
      restorePersistedStyles: () => assert.step("restore"),
    });

    sheet.phase = "retained";
    sheet.stackingAdapter.finishClosing();
    assert.true(
      registry.hasMountedSheets(stackId),
      "the hidden view is mounted"
    );
    assert.verifySteps([], "retention keeps the outlet styles alive");

    sheet.stackingAdapter.release();
    sheet.stackingAdapter.release();
    assert.verifySteps(
      ["restore"],
      "only the final release restores the styles"
    );

    registerSheet("second", stackId, "opening");
    registry.unregisterStack(stackId);
    assert.verifySteps(
      ["restore"],
      "tearing down the stack also restores styles"
    );
  });

  test("rechecks the top after every queued open and skips cancelled requests", function (assert) {
    let first;
    let second;
    registry.whenReady(stackId, () => {
      first = registerSheet("first", stackId, "mounting");
      assert.step("first");
    });
    registry.whenReady(stackId, () => {
      second = registerSheet("second", stackId, "opening");
      assert.step("second");
    });
    const cancel = registry.whenReady(stackId, () => assert.step("cancelled"));
    registry.whenReady(stackId, () => assert.step("third"));
    cancel();
    assert.verifySteps(["first"], "an idle stack grants an open immediately");

    first.phase = "open";
    first.stackingAdapter.settle();
    assert.verifySteps(
      ["second"],
      "mounting the second sheet blocks the third"
    );

    second.phase = "open";
    second.stackingAdapter.settle();
    assert.verifySteps(["third"], "the remaining request runs once");
  });

  test("an open requested inside a callback waits for the new top sheet", function (assert) {
    const parent = registerSheet("parent", stackId, "opening");
    let child;
    registry.whenReady(stackId, () => {
      assert.step("first");
      registry.whenReady(stackId, () => assert.step("third"));
      child = registerSheet("child", stackId, "opening");
    });
    registry.whenReady(stackId, () => assert.step("second"));

    parent.phase = "open";
    parent.stackingAdapter.settle();
    assert.verifySteps(["first"], "the first callback gets to mount its sheet");

    child.phase = "open";
    child.stackingAdapter.settle();
    assert.verifySteps(["second", "third"], "requests run in arrival order");
  });

  test("a pending open waits for a programmatic step to finish", function (assert) {
    const sheet = registerSheet("first");
    sheet.isStepping = true;
    registry.whenReady(stackId, () => assert.step("open"));
    assert.verifySteps([], "the step is still changing the parent offset");

    sheet.isStepping = false;
    sheet.stackingAdapter.settle();
    assert.verifySteps(["open"], "settling the parent allows the open");
  });

  test("a replacement stack cannot inherit an old pending open", function (assert) {
    const old = registerSheet("old", stackId, "opening");
    registry.whenReady(stackId, () => assert.step("stale"));
    registry.unregisterStack(stackId);

    registry.registerStack({ id: stackId });
    const next = registerSheet("new", stackId, "opening");
    registry.whenReady(stackId, () => assert.step("ready"));
    old.stackingAdapter.release();

    assert.verifySteps([], "the replacement is still opening");
    next.phase = "open";
    next.stackingAdapter.settle();
    assert.verifySteps(["ready"], "only the replacement request runs");
  });

  test("each layer receives the live travel plus intervening sheet progress", function (assert) {
    const bottom = registerSheet("bottom");
    const middle = registerSheet("middle");
    const top = registerSheet("top");
    const progress = {};
    registry.registerStackingAnimation(stackId, {
      callback: (value) => (progress.stack = value),
    });
    bottom.aggregatedStackingCallback = (value) => (progress.bottom = value);
    middle.aggregatedStackingCallback = (value) => (progress.middle = value);
    bottom.stackingAdapter.updateTravelProgress(0.5);
    middle.stackingAdapter.updateTravelProgress(0.25);

    top.stackingAdapter.notifyBelowSheets(1);
    assert.deepEqual(
      progress,
      { stack: 1.75, bottom: 1.25, middle: 1 },
      "each layer only accumulates progress above itself"
    );

    middle.stackingAdapter.release();
    top.stackingAdapter.notifyBelowSheets(0.5);
    assert.deepEqual(
      progress,
      { stack: 1, bottom: 0.5, middle: 1 },
      "the next frame no longer includes the removed sheet"
    );
  });
});
