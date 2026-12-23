import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import CreatePrivateSubcategoryButton from "discourse/components/create-private-subcategory-button";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const BUTTON = ".create-private-subcategory";

module(
  "Integration | Component | CreatePrivateSubcategoryButton",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      const build = (id, parentId) =>
        this.site.updateCategory({
          id,
          name: `Nesting ${id}`,
          slug: `nesting-${id}`,
          parent_category_id: parentId,
          can_manage_private_space: true,
          can_create_private_subcategory: true,
        });

      this.root = build(9001);
      this.child = build(9002, 9001);
      this.grandchild = build(9003, 9002);
    });

    test("with max nesting 2, shows for a root and hides for a child", async function (assert) {
      this.siteSettings.max_category_nesting = 2;

      const root = this.root;
      await render(
        <template>
          <CreatePrivateSubcategoryButton @category={{root}} />
        </template>
      );
      assert.dom(BUTTON).exists();

      const child = this.child;
      await render(
        <template>
          <CreatePrivateSubcategoryButton @category={{child}} />
        </template>
      );
      assert.dom(BUTTON).doesNotExist();
    });

    test("with max nesting 3, shows for a child and hides for a grandchild", async function (assert) {
      this.siteSettings.max_category_nesting = 3;

      const child = this.child;
      await render(
        <template>
          <CreatePrivateSubcategoryButton @category={{child}} />
        </template>
      );
      assert.dom(BUTTON).exists();

      const grandchild = this.grandchild;
      await render(
        <template>
          <CreatePrivateSubcategoryButton @category={{grandchild}} />
        </template>
      );
      assert.dom(BUTTON).doesNotExist();
    });

    test("stays hidden for a manager who could not manage the new child", async function (assert) {
      this.siteSettings.max_category_nesting = 3;
      this.root.set("can_create_private_subcategory", false);

      const root = this.root;
      await render(
        <template>
          <CreatePrivateSubcategoryButton @category={{root}} />
        </template>
      );
      assert.dom(BUTTON).doesNotExist();
    });
  }
);
