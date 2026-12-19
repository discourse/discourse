import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const USER_FIELD = {
  id: 1,
  name: "Favourite colour",
  description: "Your favourite colour",
  field_type: "text",
  requirement: "optional",
  editable: true,
  show_on_profile: false,
  show_on_user_card: false,
  searchable: false,
  show_on_signup: true,
  position: 1,
};

function userFields(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/config/user_fields", () =>
      helper.response({ user_fields: [USER_FIELD] })
    );
    server.get("/admin/config/user_fields/1", () =>
      helper.response({ user_field: USER_FIELD })
    );
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - User fields feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  userFields(needs);

  test("a user field's pages stay at today's URLs", async function (assert) {
    await visit("/admin/config/user-fields");

    assert.dom(".admin-feature-tab").doesNotExist();

    await click(".admin-user_field-item .d-table__overview-link");

    assert.strictEqual(currentURL(), "/admin/config/user-fields/1/edit");
    assert.dom(".user-field .user-field-name").exists();
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".back-button");

    assert.strictEqual(currentURL(), "/admin/config/user-fields");

    await click(".d-page-header .btn-primary");

    assert.strictEqual(currentURL(), "/admin/config/user-fields/new");

    await click(".user-field .btn-default");

    assert.strictEqual(
      currentURL(),
      "/admin/config/user-fields",
      "cancel is today's list"
    );
  });

  test("the pages under the feature tab are not found", async function (assert) {
    await visit("/admin/features/members/user-fields/user-fields/1/edit");

    assert.dom(".page-not-found").exists();
    assert.dom(".user-field .user-field-name").doesNotExist();
  });
});

acceptance(
  "Admin - User fields feature, detail pages under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    userFields(needs);

    test("the User fields tab lists the user fields", async function (assert) {
      await visit("/admin/features/members/user-fields/user-fields");

      assert
        .dom(".admin-feature-tab .admin-user_field-item")
        .exists({ count: 1 });
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("editing a user field opens its page under the tab", async function (assert) {
      await visit("/admin/features/members/user-fields/user-fields");
      await click(".admin-user_field-item .d-table__overview-link");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/user-fields/user-fields/1/edit"
      );
      assert.dom(".user-field .user-field-name").exists();
      assert.deepEqual(
        [
          ...document.querySelectorAll(
            ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
          ),
        ].map((item) => item.textContent.trim()),
        ["Admin", "Members", "User fields"],
        "the feature's trail leads to the tab"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/user-fields/user-fields",
        "back is the tab"
      );
    });

    test("leaving a user field's page returns to the tab", async function (assert) {
      await visit("/admin/features/members/user-fields/user-fields/1/edit");
      await click(".user-field .btn-default");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/user-fields/user-fields"
      );
    });

    test("a new user field opens under the tab", async function (assert) {
      await visit("/admin/features/members/user-fields/user-fields");
      await click(".d-page-subheader .btn-primary");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/user-fields/user-fields/new"
      );
      assert.dom(".user-field .user-field-name").exists();
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/config/user-fields/1/edit");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/user-fields/user-fields/1/edit"
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".user-field .user-field-name").exists();
    });
  }
);
