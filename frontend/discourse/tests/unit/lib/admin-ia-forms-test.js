import { module, test } from "qunit";
import {
  adminIaForm,
  showsSimpleForm,
} from "discourse/admin/lib/admin-ia-forms";
import { withPluginApi } from "discourse/lib/plugin-api";

module("Unit | Lib | admin IA forms", function () {
  test("a tab's `groups` make it a simple form with named cards", function (assert) {
    const tab = {
      id: "settings",
      groups: [
        { id: "credentials", settings: ["foo_key"], required: ["foo_key"] },
      ],
    };
    const form = adminIaForm({ id: "foo" }, tab);

    assert.true(form.simpleForm);
    assert.true(showsSimpleForm({ id: "foo" }, tab));
    assert.deepEqual(form.groups, [
      {
        id: "credentials",
        heading: "admin.new_navigation.settings_form.groups.credentials",
        settings: ["foo_key"],
        component: undefined,
        description: undefined,
        required: ["foo_key"],
      },
    ]);
    assert.strictEqual(
      adminIaForm({ id: "foo" }, tab),
      form,
      "the same form while the tab's groups are the same"
    );
  });

  test("a purpose-built form or a login provider's page wins over `groups`", function (assert) {
    const groups = [{ id: "credentials", settings: ["foo_key"] }];

    assert.false(
      showsSimpleForm({ id: "review" }, { id: "settings", groups }),
      "a purpose-built form keeps today's list"
    );
    assert.true(
      adminIaForm(
        { id: "single-sign-on" },
        {
          id: "oauth2",
          groups,
          route: "adminConfig.login.plugin-tab",
          routeModels: ["oauth2"],
        }
      ).ownsSettings,
      "the provider's page edits its settings"
    );
  });

  test("a plugin registers a component for its tab", function (assert) {
    const FooReports = class {};
    withPluginApi((api) =>
      api.registerAdminFeatureTabComponent("foo/reports", FooReports, {
        embedsPage: true,
      })
    );
    const form = adminIaForm({ id: "foo" }, { id: "reports" });

    assert.strictEqual(form.component, FooReports);
    assert.true(form.embedsPage);
    assert.true(
      showsSimpleForm({ id: "foo" }, { id: "reports" }),
      "the tab's settings follow the page as a simple form"
    );
    assert.strictEqual(
      adminIaForm({ id: "foo" }, { id: "settings" }),
      undefined,
      "other tabs keep the default"
    );
  });
});
