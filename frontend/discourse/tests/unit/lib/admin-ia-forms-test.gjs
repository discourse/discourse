import { module, test } from "qunit";
import {
  adminIaForm,
  replacesPage,
  showsSimpleForm,
} from "discourse/admin/lib/admin-ia-forms";
import { withPluginApi } from "discourse/lib/plugin-api";

module("Unit | Lib | admin IA forms", function () {
  test("a tab's settings are a simple form unless its form says otherwise", function (assert) {
    const tab = (item, id, extra) => [{ id: item }, { id, ...extra }];

    assert.true(
      showsSimpleForm(...tab("polls", "settings")),
      "the default, e.g. a plugin's tab"
    );
    assert.true(showsSimpleForm(...tab("anniversaries", "cake-day")));
    assert.true(
      showsSimpleForm(...tab("about-your-site", "legal")),
      "grouped in cards"
    );
    assert.false(
      showsSimpleForm(...tab("polls", "advanced", { advanced: true })),
      "the Advanced tab is the dense list"
    );
    assert.true(
      showsSimpleForm(...tab("emoji-and-reactions", "emoji")),
      "under a page of its own, e.g. the custom emoji list"
    );
    assert.false(
      showsSimpleForm(...tab("review", "settings")),
      "a purpose-built form that saves on its own keeps the list under it"
    );
  });

  test("a plugin tab's `groups` make it a simple form", function (assert) {
    const form = adminIaForm(
      { id: "foo" },
      {
        id: "settings",
        groups: [
          { id: "credentials", settings: ["foo_key"], required: ["foo_key"] },
        ],
      }
    );

    assert.true(form.simpleForm);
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
  });

  test("a plugin tab's `upcomingChange` is switched on the tab's card", function (assert) {
    const tab = { id: "bar", upcomingChange: "foo_bar_enabled" };
    const form = adminIaForm({ id: "foo" }, tab);

    assert.true(form.embedsPage);
    assert.true(form.ownsSettings);
    assert.false(
      showsSimpleForm({ id: "foo" }, tab),
      "the switch is the tab's only setting"
    );
  });

  test("a plugin tab's `linkCard` opens its page elsewhere", function (assert) {
    const tab = {
      id: "bar",
      linkCard: { href: "/bar", description: "x", label: "y" },
    };
    const form = adminIaForm({ id: "foo" }, tab);

    assert.true(replacesPage(form), "no Manage button");
    assert.true(showsSimpleForm({ id: "foo" }, tab), "settings follow it");
  });

  test("a plugin tab can replace the page it opens, and more of its routes", function (assert) {
    const tab = {
      id: "bar",
      replacesPage: true,
      pageRoutes: ["adminPlugins.show.fooBar.index"],
    };
    const form = adminIaForm({ id: "foo" }, tab);

    assert.true(replacesPage(form));
    assert.deepEqual(form.pageRoutes["adminPlugins.show.fooBar.index"](), {});
  });

  test("a plugin registers a component for its tab", function (assert) {
    const FooBar = <template>Foo</template>;
    withPluginApi((api) =>
      api.registerAdminFeatureTabComponent("foo/bar", FooBar, {
        embedsPage: true,
      })
    );
    const form = adminIaForm({ id: "foo" }, { id: "bar" });

    assert.strictEqual(form.component, FooBar);
    assert.true(replacesPage(form));
    assert.strictEqual(
      adminIaForm({ id: "foo" }, { id: "baz" }),
      undefined,
      "other tabs keep the default"
    );
  });
});
