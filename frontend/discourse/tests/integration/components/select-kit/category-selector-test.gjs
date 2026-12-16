import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import Category from "discourse/models/category";
import CategorySelector from "discourse/select-kit/components/category-selector";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";

module(
  "Integration | Component | SelectKit | CategorySelector",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.subject = selectKit();
    });

    test("with value", async function (assert) {
      const category = Category.findById(1001);
      const subcategory = Category.findById(1002);
      this.value = [category, subcategory];

      await render(
        <template><CategorySelector @categories={{this.value}} /></template>
      );

      assert.strictEqual(this.subject.header().value(), "1001,1002");
      assert.strictEqual(
        this.subject.header().label(),
        "Parent Category, Sub Category"
      );
    });

    test("has +subcategories row", async function (assert) {
      this.value = [];

      await render(
        <template><CategorySelector @categories={{this.value}} /></template>
      );
      await this.subject.expand();
      await this.subject.fillInFilter("Parent Category");

      assert.strictEqual(this.subject.rows().length, 2);
      assert
        .dom(this.subject.rowByIndex(0).el())
        .hasText("Parent Category× 95");
      assert
        .dom(this.subject.rowByIndex(1).el())
        .hasText("Parent Category× 95+ Subcategories");
    });

    test("draws the +subcategories note once, after a subcategory with children", async function (assert) {
      this.value = [];

      await render(
        <template><CategorySelector @categories={{this.value}} /></template>
      );
      await this.subject.expand();
      await this.subject.fillInFilter("Sub Category");

      const row = this.subject.rowByValue("1002+subcategories").el();
      assert
        .dom(".plus-subcategories", row)
        .exists({ count: 1 }, "the parent's badge has no note of its own");
      assert
        .dom(".badge-category__wrapper:last-child .plus-subcategories", row)
        .exists("the note follows the subcategory");
    });
  }
);
