import { tracked } from "@glimmer/tracking";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import { stubSiteSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminFeatureItemHeader", function (hooks) {
  setupRenderingTest(hooks);

  test("a tab whose page is elsewhere links to it with every model", async function (assert) {
    const section = { id: "members", name: "Members" };
    const item = {
      id: "users",
      name: "Users",
      tabs: [
        { id: "list", name: "List", hasSettings: true },
        {
          id: "sam",
          name: "Sam",
          route: "adminUser.index",
          routeModels: [1, "sam"],
        },
      ],
    };

    await render(
      <template>
        <AdminFeatureItemHeader
          @activeTabId="sam"
          @item={{item}}
          @section={{section}}
        />
      </template>
    );

    assert
      .dom(".admin-feature-item__tab[data-tab-id='sam'] a")
      .hasAttribute("href", "/admin/features/users/all-users/1/sam")
      .doesNotHaveAttribute(
        "data-auto-route",
        "a route link: leaving for the page stays in the app"
      );
    assert
      .dom(".admin-feature-item__tab[data-tab-id='sam']")
      .hasClass("active", "the shell marks the page it shows");
    assert
      .dom(".admin-feature-item__tab[data-tab-id='list'] a")
      .hasAttribute("href", "/admin/features/users/list")
      .doesNotHaveAttribute("data-auto-route", "back to a tab in the app too");
    assert
      .dom(".admin-feature-item__tab[data-tab-id='list']")
      .doesNotHaveClass("active");
  });

  test("a plugin's header actions are secondary: the tab owns the primary one", async function (assert) {
    const item = { id: "chat", name: "Chat", tabs: [] };
    const PluginActions = <template>
      <@actions.Primary class="plugin-action" @label="chat.title" />
    </template>;

    await render(
      <template>
        <AdminFeatureItemHeader
          @headerActionComponent={{PluginActions}}
          @item={{item}}
        />
      </template>
    );

    assert
      .dom(".plugin-action")
      .hasClass("btn-default")
      .doesNotHaveClass("btn-primary");
  });

  test("going from a feature without a switch to one with shows its switch", async function (assert) {
    this.owner.lookup("service:current-user").set("admin", true);
    stubSiteSettings([
      { setting: "enable_discord_logins", value: true, type: "bool" },
    ]);
    const item = tracked({ id: "logo", name: "Logo", tabs: [] });

    await render(
      <template><AdminFeatureItemHeader @item={{item.value}} /></template>
    );
    assert.dom(".admin-feature-toggle").doesNotExist();

    item.value = { id: "discord-login", name: "Discord", tabs: [] };
    await settled();
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "true");
  });
});
