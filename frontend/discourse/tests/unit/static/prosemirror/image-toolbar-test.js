import { module, test } from "qunit";
import { ImageToolbar } from "discourse/static/prosemirror/components/image-node-view";

module("Unit | prosemirror | image toolbar", function () {
  const buttonIds = (toolbar) =>
    toolbar.groups.flatMap((group) => group.buttons.map(({ id }) => id));

  test("offers the grid action only to editors that have grids", function (assert) {
    assert.true(
      buttonIds(new ImageToolbar({ addToGrid() {} })).includes(
        "image-add-to-grid"
      )
    );
    assert.false(buttonIds(new ImageToolbar()).includes("image-add-to-grid"));
  });
});
