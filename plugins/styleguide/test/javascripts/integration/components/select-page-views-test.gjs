import { click, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import Select from "discourse/plugins/styleguide/discourse/components/sections/molecules/select";
import SelectRecipes from "discourse/plugins/styleguide/discourse/components/sections/molecules/select-recipes";

const SECTION = { id: "select", category: "molecules" };

module("Styleguide | Integration | select page views", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.tagging_enabled = true;
    this.siteSettings.enable_new_select_controls = true;
    pretender.get("/badges.json", () => response({ badges: [] }));
    pretender.get("/form-templates.json", () =>
      response({ form_templates: [] })
    );
  });

  test("the group param picks the open tab", async function (assert) {
    const self = this;
    self.set("group", null);

    await render(
      <template><Select @group={{self.group}} @section={{SECTION}} /></template>
    );
    assert
      .dom(".styleguide-subnav.--views a.active")
      .hasAttribute(
        "data-test-styleguide-subnav-link",
        "start",
        "Guide by default"
      );
    assert.dom("[data-test-styleguide-group]").exists("a Guide group shows");

    self.set("group", "recipes");
    await settled();
    assert
      .dom(".styleguide-subnav.--views a.active")
      .hasAttribute("data-test-styleguide-subnav-link", "recipes");
    assert.dom("[data-recipe]").exists("the recipes show");
    assert.dom("[data-test-styleguide-group]").doesNotExist();

    self.set("group", "migrating");
    await settled();
    assert
      .dom(".styleguide-subnav.--views a.active")
      .hasAttribute("data-test-styleguide-subnav-link", "migrating");
    assert.dom("[data-pair]").exists("the pairs show");
  });

  test("a Guide group keeps the Guide tab active", async function (assert) {
    await render(
      <template><Select @group="selection" @section={{SECTION}} /></template>
    );

    assert
      .dom(".styleguide-subnav.--views a.active")
      .hasAttribute("data-test-styleguide-subnav-link", "start");
    assert.dom('[data-test-styleguide-group="selection"]').exists();
  });

  test("the recipes tab lists every recipe and filters by domain", async function (assert) {
    await render(<template><SelectRecipes /></template>);

    assert.dom("[data-recipe]").exists({ count: 19 });
    assert
      .dom("[data-recipe] .d-select, [data-recipe] .d-select-list")
      .exists({ count: 19 }, "each card renders its recipe live");

    await click('.styleguide-filter-chips__chip[data-filter="tags"]');
    assert.deepEqual(
      findAll("[data-recipe]").map((card) => card.dataset.recipe),
      ["tag", "tag_filter", "tag_group"]
    );
    assert
      .dom('.styleguide-filter-chips__chip[data-filter="tags"]')
      .hasAttribute("aria-pressed", "true");
  });
});
