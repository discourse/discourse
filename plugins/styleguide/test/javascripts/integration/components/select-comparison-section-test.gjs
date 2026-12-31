import { click, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DiscourseURL from "discourse/lib/url";
import Category from "discourse/models/category";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import SelectComparison from "discourse/plugins/styleguide/discourse/components/sections/molecules/select-comparison";

const side = (pair, which) =>
  `[data-pair="${pair}"] .styleguide-select-pair__side[data-side="${which}"]`;

async function showFamily(family) {
  await click(`.styleguide-filter-chips__chip[data-filter="${family}"]`);
}

module("Styleguide | Integration | select comparison", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.tagging_enabled = true;
    this.siteSettings.enable_new_select_controls = true;
    pretender.get("/tags/filter/search", () => response({ results: [] }));
    pretender.get("/tag_groups/filter/search", () => response({ results: [] }));
    pretender.get("/form-templates.json", () =>
      response({ form_templates: [] })
    );
    this.routeTo = sinon.stub(DiscourseURL, "routeTo");
    this.routeToUrl = sinon.stub(DiscourseURL, "routeToUrl");
  });

  test("every pair shows a select-kit control beside its replacement", async function (assert) {
    await render(<template><SelectComparison /></template>);

    let pairs = 0;
    for (const card of findAll("[data-pair]")) {
      const pair = card.dataset.pair;
      pairs++;
      assert.dom(`${side(pair, "legacy")} .select-kit`).exists(pair);
      assert
        .dom(
          `${side(pair, "current")} .d-select, ${side(pair, "current")} .d-select-list`
        )
        .exists(pair);
      assert.dom(`${side(pair, "current")} .select-kit`).doesNotExist(pair);
    }
    assert.strictEqual(pairs, 32, "All lists every pair");
  });

  test("each column is labelled with its component's name", async function (assert) {
    await render(<template><SelectComparison /></template>);

    assert
      .dom(`${side("tag_chooser", "current")} .styleguide-select-pair__label`)
      .hasText("DSelectTag");
    assert
      .dom(`${side("tag_chooser", "legacy")} .styleguide-select-pair__label`)
      .hasText("TagChooser");
  });

  test("picking in a tag drop updates the demo instead of navigating", async function (assert) {
    await render(<template><SelectComparison /></template>);

    const legacy = selectKit(`${side("tag_drop", "legacy")} .select-kit`);
    await legacy.expand();
    await legacy.selectRowByValue("no-tags");

    const tagDrop = dSelect(`${side("tag_drop", "current")} .d-select`);
    await tagDrop.open();
    const noTags = tagDrop
      .options()
      .find((row) => row.label.includes(i18n("tagging.selector_no_tags")));
    await tagDrop.select(noTags.value);

    assert
      .dom(`${side("tag_drop", "legacy")} .styleguide-select-pair__value`)
      .includesText("none", "the legacy pick updates the demo");
    assert
      .dom(`${side("tag_drop", "current")} .styleguide-select-pair__value`)
      .includesText("none", "the new pick updates the demo");
    assert.true(this.routeTo.notCalled, "no route change");
    assert.true(this.routeToUrl.notCalled, "no URL change");
  });

  test("picking in a category drop updates the demo instead of navigating", async function (assert) {
    await render(<template><SelectComparison /></template>);
    await showFamily("categories");

    const legacy = selectKit(`${side("category_drop", "legacy")} .select-kit`);
    await legacy.expand();
    await legacy.selectRowByValue(1);

    await dSelect(`${side("category_drop", "current")} .d-select`).select(1);

    assert
      .dom(
        `${side("category_drop", "legacy")} .styleguide-select-pair__value code`
      )
      .exists("the legacy pick updates the demo");
    assert
      .dom(
        `${side("category_drop", "current")} .styleguide-select-pair__value code`
      )
      .exists("the new pick updates the demo");
    assert.true(this.routeTo.notCalled, "no route change");
    assert.true(this.routeToUrl.notCalled, "no URL change");
  });

  test("a family chip narrows the pairs to that family", async function (assert) {
    await render(<template><SelectComparison /></template>);
    await showFamily("time");

    assert.deepEqual(
      findAll("[data-pair]").map((card) => card.dataset.pair),
      ["period_chooser", "timezone_input", "future_date_input_selector"]
    );
  });

  test("picking in a group dropdown updates the demo instead of navigating", async function (assert) {
    await render(<template><SelectComparison /></template>);
    await showFamily("people");

    const legacy = selectKit(`${side("group_dropdown", "legacy")} .select-kit`);
    await legacy.expand();
    await legacy.selectRowByIndex(1);

    assert.true(this.routeTo.notCalled, "no route change");
    assert.true(this.routeToUrl.notCalled, "no URL change");
  });

  test("a category pair shows the legacy pick by name and the new pick by its id", async function (assert) {
    await render(<template><SelectComparison /></template>);
    await showFamily("categories");

    const legacy = selectKit(
      `${side("category_selector", "legacy")} .select-kit`
    );
    await legacy.expand();
    await legacy.selectRowByValue(2);
    await dSelect(`${side("category_selector", "current")} .d-select`).select(
      2
    );

    assert
      .dom(
        `${side("category_selector", "legacy")} .styleguide-select-pair__value code`
      )
      .hasText(Category.findById(2).name, "a record is shown by its name");
    assert
      .dom(
        `${side("category_selector", "current")} .styleguide-select-pair__value code`
      )
      .hasText("2", "an id is shown as it is");
  });
});
