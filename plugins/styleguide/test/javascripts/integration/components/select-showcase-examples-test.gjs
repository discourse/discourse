import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DSelectDOM from "discourse/tests/helpers/ui-kit/select/d-select-dom";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import ComputedSelectExample from "discourse/plugins/styleguide/discourse/components/examples/molecules/select/content/computed";
import RideBagSelectExample from "discourse/plugins/styleguide/discourse/components/examples/molecules/select/showcases/ride-bag";
import RidePaceSelectExample from "discourse/plugins/styleguide/discourse/components/examples/molecules/select/showcases/ride-pace";

const trigger = (identifier) =>
  `[data-identifier='${identifier}'][data-trigger]`;

/** The open select's own options, wherever its panel is rendered. */
function options(selector) {
  const dom = new DSelectDOM(selector);
  return dom.options(dom.panel);
}

module("Styleguide | Integration | select showcase examples", function (hooks) {
  setupRenderingTest(hooks);

  test("the ride bag packs an item created from its search", async function (assert) {
    await render(<template><RideBagSelectExample /></template>);
    const bag = dSelect(trigger("sg-ride-bag"));

    await bag.search("bell");
    // The create row leads the list.
    await bag.selectByIndex(0);

    assert
      .dom(".d-select__chip", bag.element())
      .exists({ count: 5 }, "the new item joins the packed ones");
    assert
      .dom(".d-select__chip:last-child", bag.element())
      .includesText("bell");
  });

  test("the pace guide row counts openings without changing the pace", async function (assert) {
    await render(<template><RidePaceSelectExample /></template>);
    const pace = dSelect(trigger("sg-ride-pace"));

    await pace.open();
    assert.true(
      options(trigger("sg-ride-pace")).every((row) =>
        row.querySelector(".d-icon")
      ),
      "every pace shows its icon"
    );

    await pace.select("guide");

    assert.dom(pace.element()).includesText("Endurance");
    assert.dom("[data-test-ride-pace-event]").hasText(
      i18n("styleguide.sections.select.showcases.ride_pace.guide_count", {
        count: 1,
      })
    );
  });

  test("each observatory row shows its offset and local time", async function (assert) {
    await render(<template><ComputedSelectExample /></template>);
    await dSelect(trigger("sg-content-computed")).open();

    const rows = options(trigger("sg-content-computed"));
    assert.true(rows.length >= 3, "the observatories are listed");
    assert.true(
      rows.every(
        (row) =>
          row.querySelector(".select-examples__timezone-offset").textContent
            .length > 0 &&
          /\d/.test(row.querySelector(".select-examples__meta").textContent)
      ),
      "every row carries an offset and a time"
    );
  });
});
