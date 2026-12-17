import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminPinnedLinksModal from "discourse/components/sidebar/edit-navigation-menu/admin-pinned-links-modal";
import { DEFAULT_PINNED } from "discourse/lib/sidebar/admin-new-navigation";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminPinnedLinksModal", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.pinned = this.owner.lookup("service:admin-pinned-links");
    this.pinned.reset();
    this.closeModal = () => (this.closed = true);
  });

  test("pins and unpins links, keeping the menu order", async function (assert) {
    await render(
      <template>
        <AdminPinnedLinksModal
          @closeModal={{this.closeModal}}
          @inline={{true}}
        />
      </template>
    );

    assert
      .dom(".sidebar-admin-pinned-form__input:checked")
      .exists({ count: DEFAULT_PINNED.length });

    await click("#sidebar-admin-pinned-form__input--admin_ia_users");
    await click("#sidebar-admin-pinned-form__input--admin_ia_history");
    await click(".sidebar__edit-navigation-menu__save-button");

    assert.true(this.closed);
    assert.deepEqual(this.pinned.names, [
      ...DEFAULT_PINNED.filter((name) => name !== "admin_ia_history"),
      "admin_ia_users",
    ]);
  });

  test("filters, deselects all and resets to defaults", async function (assert) {
    await render(
      <template>
        <AdminPinnedLinksModal
          @closeModal={{this.closeModal}}
          @inline={{true}}
        />
      </template>
    );

    await fillIn(".sidebar__edit-navigation-menu__filter-input-field", "back");
    assert.dom(".sidebar-admin-pinned-form__link").exists({ count: 1 });

    await fillIn(".sidebar__edit-navigation-menu__filter-input-field", "zzz");
    assert.dom(".sidebar-admin-pinned-form__empty").exists();

    await fillIn(".sidebar__edit-navigation-menu__filter-input-field", "");
    await click(".sidebar__edit-navigation-menu__deselect-button");
    assert.dom(".sidebar-admin-pinned-form__input:checked").doesNotExist();

    await click(".sidebar__edit-navigation-menu__reset-defaults-button");
    await click(".sidebar__edit-navigation-menu__save-button");
    assert.deepEqual(this.pinned.names, DEFAULT_PINNED);
  });
});
