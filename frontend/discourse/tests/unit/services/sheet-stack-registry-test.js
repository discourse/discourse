import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import Controller from "discourse/float-kit/components/d-sheet/controller";

module("Unit | Service | sheet-stack-registry", function (hooks) {
  setupTest(hooks);

  let registry;
  let sheets;

  hooks.beforeEach(function () {
    registry = this.owner.lookup("service:sheet-stack-registry");
    sheets = [];
  });

  hooks.afterEach(function () {
    for (const sheet of sheets) {
      sheet.cleanup();
    }
  });

  function registerSheet(stackId) {
    const sheet = new Controller();
    sheets.push(sheet);
    sheet.sheetStackRegistry = registry;
    registry.registerSheetWithStack(stackId, sheet);
    return sheet;
  }

  function registerActiveSheet(stackId, { skipOpening = false } = {}) {
    const sheet = registerSheet(stackId);
    sheet.state.position.readyToGoFront(skipOpening);
    sheet.stackingAdapter.notifyParentOfOpening(skipOpening);
    if (!skipOpening) {
      sheet.state.position.advance();
      sheet.stackingAdapter.notifyParentPositionMachineNext();
    }
    sheet.updateTravelStatus("idleInside");
    sheet.stackingAdapter.updateStagingInStack(sheet.state.staging.current);
    return sheet;
  }

  test("preserves an existing stack when it is registered again", function (assert) {
    const stackId = registry.registerStack({ id: "stack" });
    const registeredStack = registry.stacks.get(stackId);
    const sheet = registerSheet(stackId);
    let animationCalls = 0;

    registry.registerStackingAnimation(stackId, {
      callback() {
        animationCalls++;
      },
    });
    registry.updateSheetStagingInStack(stackId, sheet.id, "opening");

    assert.strictEqual(registry.registerStack({ id: stackId }), stackId);
    assert.strictEqual(
      registry.stacks.get(stackId),
      registeredStack,
      "the existing stack object is retained"
    );
    assert.strictEqual(
      registry.getTopmostSheetInStack(stackId),
      sheet,
      "the registered sheet is retained"
    );
    assert.strictEqual(
      registry.getMergedStagingForStack(stackId),
      "not-none",
      "the sheet staging is retained"
    );

    registeredStack.aggregatedStackingCallback(1, () => {});

    assert.strictEqual(
      animationCalls,
      1,
      "the registered animation remains active"
    );
  });

  test("reparents an active sheet without replacing its controller", function (assert) {
    const sourceStackId = registry.registerStack({ id: "source-stack" });
    const targetStackId = registry.registerStack({ id: "target-stack" });
    const sourceParent = registerActiveSheet(sourceStackId);
    const movingSheet = registerActiveSheet(sourceStackId);
    const targetParent = registerActiveSheet(targetStackId);
    const sheetId = movingSheet.id;

    assert.true(sourceParent.state.position.isCoveredIdle);
    assert.strictEqual(sourceParent.coveredCount, 1);
    assert.true(registry.reparentSheet(targetStackId, movingSheet));
    assert.strictEqual(movingSheet.id, sheetId, "the sheet identity is stable");
    assert.strictEqual(
      movingSheet.stackId,
      targetStackId,
      "the controller points at the target stack"
    );
    assert.deepEqual(
      registry.stackSheets.get(sourceStackId).map(({ id }) => id),
      [sourceParent.id],
      "the source stack releases only the moving sheet"
    );
    assert.deepEqual(
      registry.stackSheets.get(targetStackId).map(({ id }) => id),
      [targetParent.id, movingSheet.id],
      "the target stack receives the same controller in order"
    );
    assert.strictEqual(
      registry.stackingCounts.get(sourceStackId),
      1,
      "the active count leaves the source stack"
    );
    assert.strictEqual(
      registry.stackingCounts.get(targetStackId),
      2,
      "the active count moves to the target stack"
    );
    assert.false(
      registry.stackStagingData.get(sourceStackId).has(sheetId),
      "the source stack releases the staging entry"
    );
    assert.strictEqual(
      registry.stackStagingData.get(targetStackId).get(sheetId),
      "none",
      "the target stack receives the current staging entry"
    );
    assert.true(
      sourceParent.state.position.isFrontIdle,
      "the source parent returns to the front"
    );
    assert.strictEqual(sourceParent.coveredCount, 0);
    assert.true(
      targetParent.state.position.isCoveredIdle,
      "the target parent is covered without replaying entry travel"
    );
    assert.strictEqual(targetParent.coveredCount, 1);

    assert.false(
      registry.reparentSheet(targetStackId, movingSheet),
      "repeating the target is a no-op"
    );
    assert.strictEqual(
      registry.stackSheets
        .get(targetStackId)
        .filter((sheet) => sheet === movingSheet).length,
      1,
      "the no-op cannot duplicate the controller"
    );

    registry.unregisterSheetFromStack(movingSheet);
    assert.true(
      targetParent.state.position.isFrontIdle,
      "the target parent becomes usable again"
    );
    assert.strictEqual(targetParent.coveredCount, 0);
  });

  test("moving a covered sheet leaves the top sheet in its original stack", function (assert) {
    const source = registry.registerStack({ id: "source" });
    const target = registry.registerStack({ id: "target" });
    const bottom = registerActiveSheet(source);
    const middle = registerActiveSheet(source);
    const top = registerActiveSheet(source, { skipOpening: true });

    assert.strictEqual(bottom.stackingIndex, 2);
    registry.reparentSheet(target, middle);

    assert.true(middle.state.position.isFrontIdle);
    assert.strictEqual(middle.stackingIndex, 0);
    assert.true(bottom.state.position.isCoveredIdle);
    assert.strictEqual(bottom.stackingIndex, 1);
    assert.deepEqual(
      top.belowSheetsInStack.map(({ id }) => id),
      [source, bottom.id]
    );

    registry.unregisterSheetFromStack(top);
    assert.true(bottom.state.position.isFrontIdle);
    assert.strictEqual(bottom.stackingIndex, 0);
  });

  function assertUncoveredOnUnmount(assert, parent, child) {
    registry.unregisterSheetFromStack(child);
    assert.true(parent.state.position.isFrontIdle);
    assert.true(parent.state.staging.isNone);
    assert.strictEqual(parent.coveredCount, 0);
  }

  test("unmounting a child during opening uncovers the parent", function (assert) {
    const stackId = registry.registerStack({ id: "stack" });
    const parent = registerActiveSheet(stackId);
    const child = registerSheet(stackId);
    child.state.position.readyToGoFront(false);
    child.stackingAdapter.notifyParentOfOpening();

    assert.strictEqual(parent.coveredCount, 1);
    assertUncoveredOnUnmount(assert, parent, child);
  });

  module("when a child starts closing", function (closingHooks) {
    let parent;
    let child;

    closingHooks.beforeEach(function () {
      const stackId = registry.registerStack({ id: "stack" });
      parent = registerActiveSheet(stackId);
      child = registerActiveSheet(stackId);
      child.state.position.readyToGoOut();
      child.stackingAdapter.notifyParentOfClosing();
    });

    test("unmounting during travel uncovers the parent", function (assert) {
      assert.strictEqual(parent.coveredCount, 1);
      assertUncoveredOnUnmount(assert, parent, child);
    });

    test("a close that finishes without travel releases the parent", function (assert) {
      child.handleClosedSafeToUnmount();
      assertUncoveredOnUnmount(assert, parent, child);
    });
  });

  test("reparents after the source stack has already unmounted", function (assert) {
    const sourceStackId = registry.registerStack({ id: "removed-stack" });
    const targetStackId = registry.registerStack({ id: "remaining-stack" });
    const movingSheet = registerActiveSheet(sourceStackId);

    assert.strictEqual(
      registry.stackingCounts.get(sourceStackId),
      1,
      "the active sheet is initially counted in its source stack"
    );

    registry.unregisterStack(sourceStackId);

    assert.true(registry.reparentSheet(targetStackId, movingSheet));
    assert.strictEqual(
      registry.getTopmostSheetInStack(targetStackId),
      movingSheet,
      "the target stack receives the same controller"
    );
    assert.strictEqual(
      registry.stackingCounts.get(targetStackId),
      1,
      "the active sheet is counted once in the target stack"
    );
    assert.false(
      registry.stackingCounts.has(sourceStackId),
      "detaching cannot recreate state for the removed stack"
    );
    assert.strictEqual(
      movingSheet.stackId,
      targetStackId,
      "the stale source ID is replaced by the target ID"
    );
    assert.strictEqual(
      movingSheet.stackingIndex,
      0,
      "the active sheet receives its target-stack index"
    );
  });

  test("clears persisted stack outlet styles at lifecycle boundaries", function (assert) {
    const stackId = registry.registerStack({ id: "stack" });
    const target = document.createElement("div");
    let restoreCount = 0;

    target.style.transform = "scale(0.9)";
    target.style.transformOrigin = "0 50%";
    registry.registerStackingAnimation(stackId, {
      target,
      restorePersistedStyles() {
        restoreCount++;
        target.style.transform = "rotate(5deg)";
      },
    });

    registry.incrementStackingCount(stackId);
    registry.decrementStackingCount(stackId);

    assert.strictEqual(
      target.style.transform,
      "rotate(5deg)",
      "the last closing sheet delegates restoration to the animation owner"
    );
    assert.notStrictEqual(
      target.style.transformOrigin,
      "",
      "stack cleanup retains modifier-owned static styles"
    );

    target.style.transform = "scale(0.9)";
    registry.unregisterStack(stackId);

    assert.strictEqual(
      target.style.transform,
      "rotate(5deg)",
      "unregistering the stack delegates restoration to the animation owner"
    );
    assert.strictEqual(
      restoreCount,
      2,
      "each stack lifecycle boundary requests one ownership-aware restoration"
    );
  });

  test("releases stack state when a sheet unmounts while entering", function (assert) {
    const stackId = registry.registerStack({ id: "stack" });
    const sheet = registerSheet(stackId);
    const target = document.createElement("div");
    assert.strictEqual(
      sheet.stackingIndex,
      -1,
      "a sheet registers outside the visible stack"
    );

    registry.registerStackingAnimation(stackId, {
      target,
      restorePersistedStyles() {
        target.style.transform = "rotate(5deg)";
      },
    });

    sheet.stackingAdapter.handleTravelStatusChange("entering");
    target.style.transform = "scale(0.9)";

    registry.unregisterSheetFromStack(sheet);

    assert.strictEqual(
      target.style.transform,
      "rotate(5deg)",
      "unregistering an active sheet restores the owned stack styles"
    );
  });

  test("preserves stack order through registration, covering, and uncovering", function (assert) {
    const stackId = registry.registerStack({ id: "stack" });
    const bottom = registerActiveSheet(stackId);
    const middle = registerActiveSheet(stackId);
    const top = registerActiveSheet(stackId);

    assert.deepEqual(
      [bottom.stackingIndex, middle.stackingIndex, top.stackingIndex],
      [2, 1, 0],
      "covering produces a unique depth for every visible sheet"
    );
    assert.deepEqual(
      top.belowSheetsInStack.map(({ id }) => id),
      [stackId, bottom.id, middle.id],
      "the top sheet targets every lower stacking layer"
    );

    top.state.position.readyToGoOut();
    top.stackingAdapter.notifyParentOfClosing();
    top.state.position.advance();
    top.stackingAdapter.notifyParentPositionMachineNext();

    assert.deepEqual(
      [bottom.stackingIndex, middle.stackingIndex, top.stackingIndex],
      [1, 0, -1],
      "the exiting sheet returns to the outside index before unmount"
    );

    registry.unregisterSheetFromStack(top);

    assert.deepEqual(
      middle.belowSheetsInStack.map(({ id }) => id),
      [stackId, bottom.id],
      "unmounting the exited sheet preserves the remaining stack order"
    );
  });

  test("builds cumulative travel progress for each stack layer", function (assert) {
    const stackId = registry.registerStack({ id: "stack" });
    const bottom = registerActiveSheet(stackId);
    const middle = registerActiveSheet(stackId);
    const top = registerActiveSheet(stackId);

    bottom.travelProgress = 1;
    middle.travelProgress = 2;
    top.travelProgress = 3;
    registry.updateSelfAndAboveTravelProgressSumInStack(stackId);

    const stack = registry.stacks.get(stackId);

    assert.deepEqual(
      stack.selfAndAboveTravelProgressSum,
      [0, 1, 3, 6],
      "the base stack accumulates every sheet above it"
    );
    assert.deepEqual(
      bottom.selfAndAboveTravelProgressSum,
      [0, 0, 2, 5],
      "a sheet only accumulates the sheets above its own layer"
    );
    assert.deepEqual(
      middle.selfAndAboveTravelProgressSum,
      [0, 0, 0, 3],
      "the middle sheet accumulates the top sheet"
    );
    assert.deepEqual(
      top.selfAndAboveTravelProgressSum,
      [0, 0, 0, 0],
      "the top sheet has no progress above it"
    );
  });
});
