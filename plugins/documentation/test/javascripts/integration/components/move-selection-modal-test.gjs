import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import MoveSelectionModal from "discourse/plugins/documentation/discourse/components/doc-category-index-editor/move-selection-modal";

module("Integration | Component | MoveSelectionModal", function (hooks) {
  setupRenderingTest(hooks);

  test("lists every destination in one flat list, by its path", async function (assert) {
    const destinations = [
      { label: "Getting started", targets: [{ title: "First ride" }, null] },
      { label: "Maintenance", targets: [null] },
      { label: "Maintenance / Brakes", targets: [null] },
      { label: "Maintenance / Gears", targets: [null] },
    ];
    await render(<template><ModalContainer /></template>);
    this.owner
      .lookup("service:modal")
      .show(MoveSelectionModal, { model: { destinations, move() {} } });
    await settled();

    const [destination, position] = [
      ...document.querySelectorAll(".d-modal select"),
    ];
    assert.deepEqual(
      [...destination.options].map((option) => option.textContent.trim()),
      [
        "Getting started",
        "Maintenance",
        "Maintenance / Brakes",
        "Maintenance / Gears",
      ],
      "names each subsection with its parent"
    );
    assert
      .dom("optgroup", destination)
      .doesNotExist("has no group labels repeating a section name");
    assert.deepEqual(
      [...position.options].map((option) => option.textContent.trim()),
      ["Before First ride", "At the end"],
      "lists the positions in the first destination"
    );
  });
});
