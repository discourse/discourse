import { tracked } from "@glimmer/tracking";
import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import Category from "discourse/models/category";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import CategoryControl from "discourse/plugins/discourse-workflows/admin/components/workflows/configurators/category-control";

function regularCategories() {
  return Category.list().filter(
    (category) => !category.isUncategorizedCategory
  );
}

module(
  "Integration | Component | Workflows | CategoryControl",
  function (hooks) {
    setupRenderingTest(hooks);

    test("stores one category id string by default", async function (assert) {
      this.field = tracked("");

      await render(
        <template>
          <CategoryControl
            @field={{this.field}}
            @supportsExpression={{false}}
          />
        </template>
      );

      const category = regularCategories()[0];
      const chooser = selectKit(".category-chooser");
      await chooser.expand();
      await chooser.selectRowByValue(category.id);

      assert.strictEqual(this.field.value, String(category.id));
    });

    test("stores an array of category ids when configured as multiple", async function (assert) {
      this.field = tracked([]);
      this.schema = { type: "array", ui: { multiple: true } };

      await render(
        <template>
          <CategoryControl
            @field={{this.field}}
            @schema={{this.schema}}
            @supportsExpression={{false}}
          />
        </template>
      );

      const [first, second] = regularCategories();
      const selector = selectKit(".category-selector");

      await selector.expand();
      await selector.selectRowByValue(first.id);

      assert.deepEqual(this.field.value, [first.id]);

      await selector.selectRowByValue(second.id);

      assert.deepEqual(this.field.value, [first.id, second.id]);
    });

    test("hydrates selected categories from stored ids", async function (assert) {
      const category = regularCategories()[0];
      this.field = tracked([category.id]);
      this.schema = { type: "array", ui: { multiple: true } };

      await render(
        <template>
          <CategoryControl
            @field={{this.field}}
            @schema={{this.schema}}
            @supportsExpression={{false}}
          />
        </template>
      );

      await waitFor(
        `.category-selector .select-kit-header[data-value='${category.id}']`
      );

      assert.strictEqual(
        selectKit(".category-selector").header().value(),
        String(category.id)
      );
    });

    test("ignores non-numeric stored entries when hydrating", async function (assert) {
      const category = regularCategories()[0];
      this.field = tracked(["=$json.category_ids", category.id]);
      this.schema = { type: "array", ui: { multiple: true } };

      await render(
        <template>
          <CategoryControl
            @field={{this.field}}
            @schema={{this.schema}}
            @supportsExpression={{false}}
          />
        </template>
      );

      await waitFor(
        `.category-selector .select-kit-header[data-value='${category.id}']`
      );

      assert.strictEqual(
        selectKit(".category-selector").header().value(),
        String(category.id)
      );
    });

    test("with the new select controls, a multiple control holds the stored ids, skipping non-numeric ones, and stores picks as ids", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const [first, second] = regularCategories();
      this.field = tracked(["=$json.category_ids", first.id]);
      this.schema = { type: "array", ui: { multiple: true } };

      await render(
        <template>
          <CategoryControl
            @field={{this.field}}
            @schema={{this.schema}}
            @supportsExpression={{false}}
          />
        </template>
      );

      assert.dSelect().hasChips([first.id], "the stored category is held");

      await dSelect().select(second.id);

      assert.deepEqual(this.field.value, [first.id, second.id]);
    });

    test("with the new select controls, the picker takes the field's id, description, error and disabled state", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const field = {
        id: "workflow-field",
        describedBy: "workflow-field-description",
        error: { message: "Required" },
        disabled: true,
        title: "Field",
        value: "",
        set() {},
      };

      await render(
        <template>
          <CategoryControl @field={{field}} @supportsExpression={{false}} />
        </template>
      );

      assert
        .dom(dSelect().combobox())
        .hasAttribute("id", "workflow-field")
        .hasAttribute("aria-describedby", /workflow-field-description/)
        .hasAttribute("aria-invalid", "true")
        .isDisabled();
    });
  }
);
