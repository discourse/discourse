import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import {
  findAdminIaItem,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import PreloadStore from "discourse/lib/preload-store";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const requestedNames = (query) =>
  [query["filter_names[]"] ?? query.filter_names].flat();

const setting = (name) => ({
  setting: name,
  description: `${name} description`,
  default: "",
  value: "",
  type: "string",
  category: "required",
});

module("Integration | Component | AdminFeatureTab", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) =>
      response({ site_settings: requestedNames(queryParams).map(setting) })
    );
  });

  test("shows common settings and links to the rest in All settings", async function (assert) {
    const item = { id: "trust-levels" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = {
      common: ["logo"],
      advanced: ["logo_small"],
      form: ["favicon"],
      legacy: ["old_logo"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom("[data-setting='logo']").exists();
    assert.dom("[data-setting='logo_small']").doesNotExist();
    assert
      .dom(".admin-feature-tab__advanced")
      .hasText(i18n("admin.new_navigation.tab.advanced", { count: 3 }))
      .hasAttribute("href", "/admin/all-settings?tab=trust-levels%2Fsettings");
    assert
      .dom(".admin-feature-tab__legacy")
      .hasText(i18n("admin.new_navigation.tab.legacy_hidden", { count: 1 }));
  });

  test("a tab with groups shows its settings as a simple form", async function (assert) {
    const item = { id: "rate-limits" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = { common: ["max_likes_per_day", "unique_posts_mins"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-settings-form [data-name='max_likes_per_day']").exists();
    assert.dom(".admin-settings-form [data-name='unique_posts_mins']").exists();
    assert.dom(".row.setting").doesNotExist();
  });

  test("an Overview tab shows the feature's summary", async function (assert) {
    pretender.get("/admin/feature-summaries/llms-and-usage.json", () =>
      response({ status: { state: "on", label: "On" } })
    );
    const item = { id: "llms-and-usage" };
    const tab = { id: "overview", name: "Overview", overview: true };
    const settings = {};

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-overview__status").hasText("On");
  });

  test("leaves out the setting the feature's switch edits", async function (assert) {
    const item = { id: "badges" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = { common: ["enable_badges", "max_favorite_badges"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom("[data-name='enable_badges']").doesNotExist();
    assert.dom("[data-name='max_favorite_badges']").exists();
  });

  test("a stub tab says it's coming soon", async function (assert) {
    const item = { id: "invites", icon: "paper-plane", description: "Invite" };
    const tab = { id: "invites", name: "Invites", stub: true };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{hash}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".--admin-feature-stub")
      .includesText(i18n("admin.new_navigation.tab.coming_soon"))
      .doesNotIncludeText("Invite", "the header already describes it");
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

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
    const settings = {};

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );
    assert.dom(".admin-feature-tab__description").doesNotExist();

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{other}} />
      </template>
    );
    assert
      .dom(".admin-feature-tab__description")
      .hasText("Every account, by list.");
  });

  test("links to today's page for what isn't a setting", async function (assert) {
    const tab = {
      id: "emoji",
      name: "Emoji",
      hasSettings: true,
      href: "/admin/customize/emojis",
    };
    const settings = { common: ["enable_emoji"] };

    await render(
      <template>
        <AdminFeatureTab @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-feature-tab__page")
      .hasText(i18n("admin.new_navigation.tab.manage", { name: "Emoji" }));
    assert
      .dom(".admin-feature-tab__page")
      .hasAttribute("href", "/admin/customize/emojis");
  });

  test("has no filter, and every setting shown needs no link", async function (assert) {
    const item = { id: "trust-levels" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = {
      common: Array.from({ length: 12 }, (_, i) => `logo_${i}`),
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom("[data-setting='logo_11']").exists();
    assert.dom(".admin-site-settings-filter-controls__input").doesNotExist();
    assert.dom(".admin-feature-tab__advanced").doesNotExist();
  });

  test("renders nothing extra for a tab without settings", async function (assert) {
    const tab = { id: "settings", name: "Settings" };

    await render(
      <template><AdminFeatureTab @settings={{hash}} @tab={{tab}} /></template>
    );

    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert.dom(".admin-feature-tab__advanced").doesNotExist();
    assert.dom(".admin-feature-tab__legacy").doesNotExist();
  });

  test("shows the tab's purpose-built form", async function (assert) {
    const item = { id: "discussion" };
    const tab = { id: "posting", name: "Posting", hasSettings: true };
    const settings = { form: ["topic_views_heat_low"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-heat-presets").exists();
  });

  test("a form that embeds today's page replaces the common settings and the page link", async function (assert) {
    const item = { id: "login-providers" };
    const tab = {
      id: "apple",
      name: "Apple",
      hasSettings: true,
      route: "adminConfig.login.plugin-tab",
      routeModels: ["apple"],
    };
    const settings = {
      common: ["enable_apple_login"],
      advanced: ["apple_verbose_logging"],
    };
    let area;
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
      area = queryParams.filter_area;
      return response({ site_settings: [setting("apple_client_id")] });
    });

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.strictEqual(area, "apple");
    assert.dom("[data-setting='apple_client_id']").exists();
    assert.dom("[data-setting='enable_apple_login']").doesNotExist();
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(".admin-feature-tab__advanced")
      .hasText(i18n("admin.new_navigation.tab.advanced", { count: 2 }));
  });

  test("an Advanced tab lists the feature's other settings as a dense list", async function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/general": { common: ["title"], form: ["extra"] },
      "about-your-site/site-admin": {
        common: ["global_notice"],
        advanced: ["svg_icon_subset"],
        legacy: ["old_about"],
      },
    });
    const item = findAdminIaItem("site", "about-your-site");
    const tab = item.tabs.find((t) => t.advanced);
    const settings = tabSettings(item, tab);

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom(".row.setting[data-setting='svg_icon_subset']").exists();
    assert.dom(".row.setting .setting-label").exists("classic rows");
    assert.dom(".admin-settings-form").doesNotExist();
    assert
      .dom(".admin-feature-tab__advanced")
      .hasText(i18n("admin.new_navigation.tab.advanced", { count: 5 }))
      .hasAttribute("href", "/admin/all-settings?tab=about-your-site");
    assert
      .dom(".admin-feature-tab__legacy")
      .hasText(i18n("admin.new_navigation.tab.legacy_hidden", { count: 1 }));
  });

  test("the other tabs of a feature with an Advanced tab don't link to All settings", async function (assert) {
    const item = findAdminIaItem("site", "about-your-site");
    const tab = item.tabs.find((t) => t.id === "legal");
    const settings = { common: ["tos_url"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-settings-form [data-name='tos_url']").exists();
    assert.dom(".admin-feature-tab__advanced").doesNotExist();
  });

  test("embeds today's page above the common settings", async function (assert) {
    const item = { id: "emoji-and-reactions" };
    const tab = {
      id: "emoji",
      name: "Emoji",
      hasSettings: true,
      route: "adminEmojis",
    };
    const settings = { common: ["emoji_set"] };
    pretender.get("/admin/config/emoji.json", () =>
      response([{ name: "party_parrot", url: "/images/avatar.png" }])
    );

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-tab__page-embed").includesText("party_parrot");
    assert.dom("[data-setting='emoji_set']").exists();
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });
});
