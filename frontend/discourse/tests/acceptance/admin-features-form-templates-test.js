import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function formTemplates(needs) {
  needs.site({
    categories: [
      { id: 1, name: "General", slug: "general", form_template_ids: [1] },
    ],
  });
  needs.pretender((server, helper) => {
    server.get("/admin/customize/form-templates.json", () =>
      helper.response({
        form_templates: [
          { id: 1, name: "Bug report", template: "", is_editable: true },
        ],
      })
    );
    server.get("/admin/customize/form-templates/1.json", () =>
      helper.response({
        form_template: {
          id: 1,
          name: "Bug report",
          template: "- type: input\n  id: summary",
          is_editable: true,
        },
      })
    );
    server.get("/admin/customize/form-templates/2.json", () => [404, {}, ""]);
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Form templates feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ enable_form_templates: true });
    formTemplates(needs);

    test("the form templates list is today's page", async function (assert) {
      await visit("/admin/customize/form-templates");

      assert.strictEqual(currentURL(), "/admin/customize/form-templates");
      assert
        .dom(".form-templates__table .admin-list-item")
        .exists({ count: 1 });
      assert.dom(".form-templates--info").exists();
      assert
        .dom(".form-templates__table .admin-list-item")
        .includesText("General", "lists the categories using it");
      assert.dom(".admin-feature-tab").doesNotExist();
    });

    test("a template's pages stay at today's URLs", async function (assert) {
      await visit("/admin/customize/form-templates");
      await click(".btn-edit-template");

      assert.strictEqual(currentURL(), "/admin/customize/form-templates/1");
      assert.dom(".edit-form-template .form-templates__form").exists();
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

      await click(".back-button");

      assert.strictEqual(currentURL(), "/admin/customize/form-templates");

      await click(".form-templates .btn-primary");

      assert.strictEqual(currentURL(), "/admin/customize/form-templates/new");
    });

    test("the pages under the feature tab are not found", async function (assert) {
      await visit("/admin/features/community/composer/form-templates/1");

      assert.dom(".page-not-found").exists();
      assert.dom(".edit-form-template").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Form templates feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true, enable_form_templates: true });
    formTemplates(needs);

    test("the Form templates tab lists the templates", async function (assert) {
      await visit("/admin/features/community/composer/form-templates");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/composer/form-templates"
      );
      assert
        .dom(".admin-feature-tab .form-templates__table .admin-list-item")
        .exists({ count: 1 });
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Form templates feature, detail pages under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true, enable_form_templates: true });
    formTemplates(needs);

    test("editing a template opens its page under the tab", async function (assert) {
      await visit("/admin/features/community/composer/form-templates");
      await click(".btn-edit-template");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/composer/form-templates/1"
      );
      assert.dom(".edit-form-template .form-templates__form").exists();
      assert.deepEqual(
        [
          ...document.querySelectorAll(
            ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
          ),
        ].map((item) => item.textContent.trim()),
        ["Admin", "Community", "Composer", "Form templates"],
        "the feature's trail leads to the tab"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/composer/form-templates",
        "back is the tab"
      );
    });

    test("leaving a template's page returns to the tab", async function (assert) {
      await visit("/admin/features/community/composer/form-templates/1");
      await click(".form-templates__form .footer-buttons .btn-default");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/composer/form-templates"
      );
    });

    test("a deleted template's page leaves the app working", async function (assert) {
      await visit("/admin/features/community/composer/form-templates");
      await visit("/admin/customize/form-templates/2");

      assert.dom(".page-not-found").exists();

      await visit("/admin/features/community/composer/form-templates");

      assert.dom(".page-not-found").doesNotExist();
      assert.dom(".form-templates__table").exists();
    });

    test("a new template opens under the tab", async function (assert) {
      await visit("/admin/features/community/composer/form-templates");
      await click(".d-page-header .btn-primary");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/composer/form-templates/new"
      );
      assert.dom(".new-form-template .form-templates__form").exists();
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/customize/form-templates/1");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/composer/form-templates/1"
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".edit-form-template .form-templates__form").exists();
    });
  }
);
