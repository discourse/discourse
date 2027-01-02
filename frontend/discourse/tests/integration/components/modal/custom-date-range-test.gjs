import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import CustomDateRange from "discourse/admin/components/modal/custom-date-range";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Modal | CustomDateRange", function (hooks) {
  setupRenderingTest(hooks);

  // parity: dashboard.pbc.custom-date-range-modal
  test("refreshing applies the chosen range and closes", async function (assert) {
    const startDate = moment("2026-03-01").startOf("day");
    const endDate = moment("2026-03-31").endOf("day");
    let applied;

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(CustomDateRange, {
      model: {
        startDate,
        endDate,
        setCustomDateRange: (from, to) => (applied = [from, to]),
      },
    });
    await settled();

    assert
      .dom(
        ".custom-date-range-modal .d-date-time-input-range .d-date-time-input"
      )
      .exists({ count: 2 }, "offers a start and an end date");

    await click(".custom-date-range-modal .d-modal__footer .btn");
    assert.deepEqual(
      applied.map((date) => date.valueOf()),
      [startDate.valueOf(), endDate.valueOf()],
      "applies the range"
    );
    assert.dom(".custom-date-range-modal").doesNotExist("closes the modal");
  });
});
