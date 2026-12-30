import { module, test } from "qunit";
import sinon from "sinon";
import PostTextSelection from "discourse/components/post-text-selection";

module("Unit | Component | PostTextSelection", function () {
  test("ignores collapsed selections with inaccessible range endpoints", function (assert) {
    const stub = sinon.stub(window, "getSelection").returns({
      rangeCount: 1,
      isCollapsed: true,
      getRangeAt() {
        return {
          collapsed: true,
          endContainer: {
            get classList() {
              throw new Error(
                'Permission denied to access property "classList"'
              );
            },
          },
        };
      },
    });

    try {
      assert.strictEqual(
        PostTextSelection.prototype.computeCurrentCooked(),
        undefined,
        "ignores the collapsed selection without accessing classList"
      );
    } finally {
      stub.restore();
    }
  });
});
