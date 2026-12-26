import { tracked } from "@glimmer/tracking";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureItemHeader from "discourse/admin/components/admin-feature-item-header";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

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
      .hasAttribute("href", "/admin/users/1/sam")
      .doesNotHaveAttribute(
        "data-auto-route",
        "a route link: leaving for the page stays in the app"
      );
    assert
      .dom(".admin-feature-item__tab[data-tab-id='sam']")
      .hasClass("active", "the shell marks the page it shows");
    assert
      .dom(".admin-feature-item__tab[data-tab-id='list'] a")
      .hasAttribute("href", "/admin/features/members/users/list")
      .doesNotHaveAttribute("data-auto-route", "back to a tab in the app too");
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

  test("the open tab's actions show in the header, after its own", async function (assert) {
    this.owner.lookup("service:current-user").set("admin", true);
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
          { setting: "enable_badges", value: true, type: "bool" },
        ],
      })
    );
    const item = { id: "badges", name: "Badges", tabs: [] };
    const takesTabActions = tracked(true);
    const PluginActions = <template>
      <@actions.Default @translatedLabel="Export" />
    </template>;

    await render(
      <template>
        <AdminFeatureItemHeader
          @headerActionComponent={{PluginActions}}
          @item={{item}}
          @takesTabActions={{takesTabActions.value}}
        />
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Default @translatedLabel="Import" />
            <actions.Primary @translatedLabel="Add" />
          </:actions>
        </DPageSubheader>
      </template>
    );

    assert.dom(".d-page-subheader").doesNotExist("nothing is left below");
    assert.deepEqual(
      [
        ...document.querySelectorAll(
          ".d-page-header__actions .d-toggle-switch, .d-page-header__actions .btn"
        ),
      ].map((element) =>
        element.matches(".d-toggle-switch")
          ? "switch"
          : element.title || element.textContent.trim()
      ),
      [
        "switch",
        i18n("admin.new_navigation.favorite.add"),
        "Export",
        "Import",
        "Add",
      ]
    );

    takesTabActions.value = false;
    await settled();
    assert
      .dom(".d-page-subheader .btn-primary")
      .hasText("Add", "the actions are back in the tab");
  });

  test("the breadcrumbs of a page a tab opens end with the feature", async function (assert) {
    const item = { id: "concepts", name: "Concepts", tabs: [] };
    const crumbs = [
      { label: "AI", path: "/admin/features/ai" },
      { label: "Concepts", path: "/admin/features/ai/concepts" },
    ];

    await render(
      <template>
        <AdminFeatureItemHeader
          @breadcrumbs={{crumbs}}
          @item={{item}}
          @takesTabActions={{true}}
        />
        <DBreadcrumbsItem @label="Concepts" @path="/admin/plugins/concepts" />
      </template>
    );

    assert.deepEqual(
      [...document.querySelectorAll(".d-breadcrumbs__item")].map((crumb) =>
        crumb.textContent.trim()
      ),
      ["Admin", "AI", "Concepts"]
    );
  });

  test("going from a feature without a switch to one with shows its switch", async function (assert) {
    this.owner.lookup("service:current-user").set("admin", true);
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [
          { setting: "enable_badges", value: true, type: "bool" },
        ],
      })
    );
    const item = tracked({ id: "logo", name: "Logo", tabs: [] });

    await render(
      <template><AdminFeatureItemHeader @item={{item.value}} /></template>
    );
    assert.dom(".admin-feature-toggle").doesNotExist();

    item.value = { id: "badges", name: "Badges", tabs: [] };
    await settled();
    assert.dom(".d-toggle-switch__checkbox").hasAria("checked", "true");
  });
});
