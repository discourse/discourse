import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import WindowedListCoordinator from "discourse/ui-kit/select/-internals/coordinators/windowed-list-coordinator";

function coordinator(engine = { hasValue: false, filter: "" }) {
  return new WindowedListCoordinator({
    engine,
    feedback: {},
    getListboxId: () => "listbox",
    isStaticModal: () => false,
    onStillLoading() {},
  });
}

function row(key, flags = {}, groupOrdinal) {
  return { key, isSkeleton: false, flags, groupOrdinal, item: { id: key } };
}

/** An option element as the roving modifier reports it. */
function optionElement(key, index) {
  const element = document.createElement("li");
  element.dataset.optionKey = key;
  element.dataset.index = String(index);
  return element;
}

module(
  "Unit | ui-kit | select | WindowedListCoordinator | kept row",
  function (hooks) {
    setupTest(hooks);

    const before = ["a", "b", "tail"].map(row);
    // A large page lands ahead of the last row, as when rows follow the source rows.
    const after = [
      row("a"),
      row("b"),
      ...Array.from({ length: 100 }, (_, index) => row(`new-${index}`)),
      row("tail"),
    ];

    test("the cursor row stays mounted by its key when rows shift ahead of it", function (assert) {
      const list = coordinator();
      list.trackActiveOption(optionElement("tail", before.length - 1));

      assert.deepEqual(
        list.mountedRows(after)([]),
        [after.length - 1],
        "the row now at the cursor's key is kept, not the row at its old index"
      );
    });

    test("a clicked row stays mounted by its key when rows shift ahead of it", function (assert) {
      const list = coordinator();
      list.trackActiveOption(optionElement("tail", before.length - 1), {
        pointer: true,
      });

      assert.deepEqual(
        list.mountedRows(after)([]),
        [after.length - 1],
        "a pointer press keeps its row even though it shows no highlight"
      );
    });

    test("the old index is kept when the cursor's row has left the list", function (assert) {
      const list = coordinator();
      list.trackActiveOption(optionElement("tail", 2));

      assert.deepEqual(
        list.mountedRows(["a", "b", "c", "d"].map(row))([]),
        [2],
        "without its key in the rows, the cursor keeps its position"
      );
    });

    test("the cursor row is kept over the held selection", function (assert) {
      const list = coordinator({ hasValue: true, filter: "" });
      const rows = [row("a", { selected: true }), row("b"), row("tail")];
      list.trackActiveOption(optionElement("tail", 2));

      assert.deepEqual(
        list.mountedRows(rows)([]),
        [2],
        "the row aria-activedescendant names stays mounted"
      );
    });

    test("every mounted option keeps its group's text boundaries mounted", function (assert) {
      const list = coordinator();
      const rows = [
        row("first", { textBoundary: true }, 0),
        row("a", {}, 0),
        row("second", { textBoundary: true }, 1),
        row("b", {}, 1),
      ];

      assert.deepEqual(
        list.mountedRows(rows)([1, 3]),
        [0, 2],
        "each option's description points at a mounted heading"
      );
    });
  }
);
