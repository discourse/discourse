import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminFeatureTab", function (hooks) {
  setupRenderingTest(hooks);

  test("shows its description only when the feature's doesn't say it", async function (assert) {
    const item = {
      id: "users",
      description: "Manage the people on your site.",
    };
    const tab = {
      id: "all-users",
      name: "All users",
      description: "Manage the people on your site.",
    };
    const other = { ...tab, description: "Every account, by list." };

    await render(
      <template><AdminFeatureTab @item={{item}} @tab={{tab}} /></template>
    );
    assert.dom(".admin-feature-tab__description").doesNotExist();

    await render(
      <template><AdminFeatureTab @item={{item}} @tab={{other}} /></template>
    );
    assert
      .dom(".admin-feature-tab__description")
      .hasText("Every account, by list.");
  });

  test("a list that still lives on today's page links to it", async function (assert) {
    const item = { id: "links" };
    const tab = {
      id: "redirects",
      name: "Redirects",
      href: "/admin/redirects",
    };

    await render(
      <template><AdminFeatureTab @item={{item}} @tab={{tab}} /></template>
    );

    assert
      .dom(".admin-feature-tab__page")
      .hasText(i18n("admin.new_navigation.tab.manage", { name: "Redirects" }))
      .hasAttribute("href", "/admin/redirects");
    assert.dom(".admin-feature-tab__page-embed").doesNotExist();
  });

  test("a feature's only page is named after the feature", async function (assert) {
    const item = { id: "developer" };
    const tab = { id: "settings", name: "Settings", href: "/logs" };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @pageName="Error logs" @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-feature-tab__page")
      .hasText(i18n("admin.new_navigation.tab.manage", { name: "Error logs" }));
  });

  test("embeds today's page for a list, without its settings", async function (assert) {
    const item = { id: "emoji-and-reactions" };
    const tab = {
      id: "emoji",
      name: "Emoji",
      hasSettings: true,
      route: "adminEmojis",
    };
    pretender.get("/admin/config/emoji.json", () =>
      response([{ name: "party_parrot", url: "/images/avatar.png" }])
    );

    await render(
      <template><AdminFeatureTab @item={{item}} @tab={{tab}} /></template>
    );

    assert.dom(".admin-feature-tab__page-embed").includesText("party_parrot");
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(".admin-feature-tab [data-setting]")
      .doesNotExist("its settings are a section of the Settings tab");
  });

  test("renders nothing extra for a tab without a page", async function (assert) {
    const item = { id: "x" };
    const tab = { id: "settings", name: "Settings" };

    await render(
      <template><AdminFeatureTab @item={{item}} @tab={{tab}} /></template>
    );

    assert.dom(".admin-feature-tab").hasNoText();
  });
});
