import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DNavigation from "discourse/components/d-navigation";
import { addNavItem } from "discourse/models/nav-item";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | DNavigation", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    const categories = this.site.categoriesList
      .filter((category) => !category.parent_category_id)
      .slice(0, 4);
    this.site.setProperties({ categories });

    this.currentUser.set(
      "indirectly_muted_category_ids",
      categories.slice(0, 3).map((category) => category.id)
    );
  });

  test("filters indirectly muted categories", async function (assert) {
    await render(<template><DNavigation @filterMode="categories" /></template>);
    await click(".category-drop .select-kit-header-wrapper");

    assert
      .dom(".category-row")
      .exists({ count: 1 }, "displays only categories that are not muted");
    assert.dom(".category-row .badge-category span").hasText("dev");
  });

  test("renders an extra item whose init reads its href", async function (assert) {
    addNavItem({
      name: "custom",
      displayName: "Custom",
      href: "/custom",
      init: (item) => (item.title = item.href),
    });

    await render(<template><DNavigation @filterMode="latest" /></template>);

    assert.dom(".nav-pills .custom").hasAttribute("title", "/custom");
  });

  test("offers a private subcategory only while another level can be nested", async function (assert) {
    const build = (id, parentId, canCreate = true) =>
      this.site.updateCategory({
        id,
        name: `Nesting ${id}`,
        slug: `nesting-${id}`,
        parent_category_id: parentId,
        can_manage_private_space: true,
        can_create_private_subcategory: canCreate,
      });
    const root = build(9001);
    const child = build(9002, 9001);
    const grandchild = build(9003, 9002);
    const notCreatable = build(9004, undefined, false);

    for (const [category, nesting, offered, message] of [
      [root, 2, true, "a root with two levels"],
      [child, 2, false, "a child with two levels"],
      [child, 3, true, "a child with three levels"],
      [grandchild, 3, false, "a grandchild with three levels"],
      [notCreatable, 3, false, "a manager who could not manage the new child"],
    ]) {
      this.siteSettings.max_category_nesting = nesting;
      await render(
        <template>
          <DNavigation @category={{category}} @filterMode="latest" />
        </template>
      );
      assert
        .dom(".tag-category-admin-dropdown")
        .exists({ count: offered ? 1 : 0 }, message);
      assert
        .dom(".edit-category")
        .exists({ count: offered ? 0 : 1 }, `${message}: edit button`);
    }
  });
});
