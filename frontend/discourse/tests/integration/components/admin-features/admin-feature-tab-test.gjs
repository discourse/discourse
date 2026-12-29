import Component from "@glimmer/component";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { THRESHOLDS } from "discourse/admin/components/admin-heat-presets";
import {
  findAdminIaFeature,
  findAdminIaItem,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import { setPrefix } from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import PreloadStore from "discourse/lib/preload-store";
import { stubSiteSettings } from "discourse/tests/helpers/admin-ia-helpers";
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

  test("a plugin can replace a tab, whose page then doesn't load", async function (assert) {
    pretender.get("/admin/api/keys", () => {
      assert.step("loaded");
      return response({ keys: [] });
    });
    withPluginApi((api) => {
      const Upsell = <template>
        <p class="upsell">{{@outletArgs.item.id}}/{{@outletArgs.tab.id}}</p>
      </template>;
      api.renderInOutlet("admin-api-keys", Upsell);
      api.renderInOutlet(
        "admin-feature-tab",
        class extends Component {
          get gated() {
            return this.args.outletArgs.item.id === "discourseconnect";
          }

          <template>
            {{#if this.gated}}
              <Upsell @outletArgs={{@outletArgs}} />
            {{else}}
              {{yield}}
            {{/if}}
          </template>
        }
      );
    });

    const { item } = findAdminIaFeature("api-keys");
    const tab = item.tabs[0];
    const settings = {};
    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );
    assert.dom(".upsell").hasText("api-keys/api-keys", "by its own outlet");
    assert.verifySteps([]);

    const connect = { id: "discourseconnect" };
    const connectTab = { id: "settings", hasSettings: true };
    const connectSettings = { common: ["discourse_connect_url"] };
    await render(
      <template>
        <AdminFeatureTab
          @item={{connect}}
          @settings={{connectSettings}}
          @tab={{connectTab}}
        />
      </template>
    );
    assert
      .dom(".upsell")
      .hasText("discourseconnect/settings", "by every tab's");
    assert.dom(".admin-settings-form").doesNotExist();
  });

  test("shows common settings, without a link to All settings", async function (assert) {
    const item = { id: "example-feature" };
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

    assert.dom(".admin-settings-form [data-name='logo']").exists();
    assert.dom("[data-name='logo_small']").doesNotExist();
    assert.dom("a[href*='/admin/all-settings']").doesNotExist();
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

  test("About your site › Community is a simple form, without page wrappers", async function (assert) {
    const item = findAdminIaItem("site", "about-your-site");
    const tab = item.tabs.find((t) => t.id === "community");
    const settings = { common: ["title"], form: ["about_page_extra_groups"] };
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) =>
      response({
        site_settings: requestedNames(queryParams).map((name) => ({
          ...setting(name),
          type: name.endsWith("_groups") ? "group_list" : "string",
        })),
      })
    );

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-settings-form [data-group='about'] [data-name='title']")
      .exists();
    assert
      .dom("[data-group='team'] [data-name='about_page_extra_groups']")
      .exists();
    assert.dom(".admin-config-area").doesNotExist();
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("a tab's declared groups are its cards, with their descriptions", async function (assert) {
    const item = { id: "foo" };
    const tab = {
      id: "settings",
      name: "Settings",
      hasSettings: true,
      groups: [
        { id: "credentials", settings: ["foo_client_id", "foo_secret"] },
        {
          id: "accounts",
          settings: ["foo_login_enabled"],
          description: "admin.new_navigation.tab.coming_soon_body",
        },
      ],
    };
    const settings = {
      common: ["foo_client_id", "foo_secret", "foo_login_enabled"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-settings-form__card")
      .exists({ count: 2 }, "no setting is left for an untitled card");
    assert.dom("[data-group='credentials'] [data-name='foo_secret']").exists();
    assert
      .dom("[data-group='accounts']")
      .includesText(i18n("admin.new_navigation.settings_form.groups.accounts"))
      .includesText(i18n("admin.new_navigation.tab.coming_soon_body"));
  });

  test("a feature that's on says what it lost", async function (assert) {
    this.owner.lookup("service:current-user").set("admin", true);
    const { item } = findAdminIaFeature("google-login");
    const [tab] = item.tabs;
    const settings = { common: item.setupSettings };
    stubSiteSettings([
      { setting: "enable_google_oauth2_logins", value: true, type: "bool" },
      ...settings.common.map(setting),
    ]);
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: { enable_google_oauth2_logins: "Set the ID." } })
    );

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom("[data-group='setup'] .d-toggle-switch__checkbox").isEnabled();
    assert.dom(".admin-feature-setup__missing").hasText("Set the ID.");
  });

  test("a Set up card has what the switch needs, and the switch", async function (assert) {
    this.owner.lookup("service:current-user").set("admin", true);
    const item = findAdminIaFeature("google-login").item;
    const [tab] = item.tabs;
    const settings = {
      common: [...item.setupSettings, "google_oauth2_prompt"],
    };
    let ready = false;
    stubSiteSettings([
      { setting: "enable_google_oauth2_logins", value: false, type: "bool" },
      ...settings.common.map((name) => ({
        setting: name,
        value: "",
        type: "string",
      })),
    ]);
    pretender.get("/admin/features/setup.json", () =>
      response({
        needs_setup: ready
          ? {}
          : { enable_google_oauth2_logins: "Set the ID." },
      })
    );
    const titled = { ...tab, setupOnly: false };
    const untitled = { ...tab, setupOnly: true };

    await render(
      <template>
        <AdminFeatureTab
          @item={{item}}
          @settings={{settings}}
          @tab={{titled}}
        />
      </template>
    );
    assert
      .dom("[data-group='setup'] .admin-config-area-card__title")
      .hasText(i18n("admin.new_navigation.settings_form.groups.setup"));
    assert.dom("[data-group='setup'] [data-name]").exists({ count: 2 });
    assert.dom("[data-name='google_oauth2_prompt']").exists();
    assert.dom("[data-group='setup'] .d-toggle-switch__checkbox").isDisabled();
    assert
      .dom(".admin-feature-setup__missing")
      .hasText(i18n("admin.new_navigation.toggle.fill_in_first"));

    ready = true;
    await this.owner.lookup("service:admin-feature-toggles").recheckSetup();
    await settled();
    assert.dom("[data-group='setup'] .d-toggle-switch__checkbox").isEnabled();
    assert.dom(".admin-feature-setup__missing").doesNotExist();

    await render(
      <template>
        <AdminFeatureTab
          @item={{item}}
          @settings={{settings}}
          @tab={{untitled}}
        />
      </template>
    );
    assert
      .dom("[data-group='setup'] .admin-config-area-card__title")
      .doesNotExist("its tab is called Set up");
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

  test("a login provider's switch is its header's, not a field of its form", async function (assert) {
    const item = { id: "discord-login" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = {
      common: ["enable_discord_logins", "discord_client_id", "discord_secret"],
    };
    this.owner.lookup("service:current-user").set("admin", true);
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) =>
      response({
        site_settings: requestedNames(queryParams).map((name) =>
          name.startsWith("enable_")
            ? { ...setting(name), type: "bool", value: "false" }
            : setting(name)
        ),
      })
    );

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".d-toggle-switch").doesNotExist();
    assert.dom("[data-name='enable_discord_logins']").doesNotExist();
    assert.dom("[data-name='discord_client_id']").exists();
  });

  test("a simple form with only form-level settings shows them", async function (assert) {
    const item = { id: "badges" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = { form: ["max_favorite_badges"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-settings-form [data-name='max_favorite_badges']")
      .exists();
  });

  test("leaves out the switch's setting when it's placed on the form too", async function (assert) {
    const item = { id: "badges" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = {
      common: ["max_favorite_badges"],
      form: ["enable_badges"],
    };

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

  test("a tab whose page is elsewhere, opened directly, links to it", async function (assert) {
    setPrefix("/forum");
    const tab = { id: "reports", name: "Reports", href: "/admin/reports" };

    await render(
      <template><AdminFeatureTab @settings={{hash}} @tab={{tab}} /></template>
    );

    assert
      .dom(".admin-feature-tab__page")
      .hasAttribute("href", "/forum/admin/reports");
  });

  test("Setup wizard's tab opens the wizard from a card", async function (assert) {
    setPrefix("/forum");
    const item = { id: "setup-wizard" };
    const tab = {
      id: "setup-wizard",
      name: "Setup wizard",
      href: "/wizard",
      linkCard: {
        href: "/wizard",
        description: "admin.new_navigation.setup_wizard.description",
        label: "admin.new_navigation.setup_wizard.open",
      },
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{hash}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-feature-link-card a")
      .hasAttribute("href", "/forum/wizard");
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("an upcoming change's card leads the tab's settings", async function (assert) {
    pretender.get("/admin/config/upcoming-changes", () =>
      response({
        upcoming_changes: [
          {
            setting: "example_enabled",
            humanized_name: "Example enabled",
            upcoming_change: { enabled_for: "no_one" },
          },
        ],
      })
    );
    const item = { id: "example-feature" };
    const tab = {
      id: "settings",
      name: "Settings",
      hasSettings: true,
      upcomingChange: "example_enabled",
    };
    const settings = { common: ["logo"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-feature-upcoming-change .admin-config-area-card__title")
      .hasText("Example enabled");
    assert.dom(".admin-settings-form [data-name='logo']").exists();
  });

  test("has no filter, and every setting shown needs no link", async function (assert) {
    const item = { id: "example-feature" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = {
      common: Array.from({ length: 12 }, (_, i) => `logo_${i}`),
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom("[data-name='logo_11']").exists();
    assert
      .dom(".admin-site-settings-filter-controls .d-filter-controls__input")
      .doesNotExist();
  });

  test("renders nothing extra for a tab without settings", async function (assert) {
    const tab = { id: "settings", name: "Settings" };

    await render(
      <template><AdminFeatureTab @settings={{hash}} @tab={{tab}} /></template>
    );

    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert.dom(".admin-feature-tab__legacy").doesNotExist();
  });

  test("a simple form also shows the settings placed on its form", async function (assert) {
    const item = { id: "uploads-and-previews" };
    const tab = { id: "onebox", name: "Onebox", hasSettings: true };
    const settings = {
      common: ["blocked_onebox_domains"],
      form: ["facebook_app_access_token"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-settings-form [data-name='facebook_app_access_token']")
      .exists();
  });

  test("Posting's Advanced tab leads with the heat presets", async function (assert) {
    const item = { id: "posting" };
    const tab = { id: "advanced", name: "Advanced", advanced: true };
    const settings = {
      common: ["automatic_topic_heat_values", ...THRESHOLDS],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-filtered-site-settings > .admin-heat-presets:first-child")
      .exists();
    assert.dom(".row.setting[data-setting='topic_views_heat_low']").exists();
  });

  test("an Advanced tab lists the feature's other settings as a dense list", async function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/community": { common: ["title"], form: ["extra"] },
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
    assert.dom(".row.setting .form-kit.--horizontal").exists("FormKit rows");
    assert.dom(".admin-settings-form").doesNotExist();
    assert.dom(".admin-feature-tab__description").doesNotExist();
    assert
      .dom(".admin-feature-tab__legacy")
      .hasText(i18n("admin.new_navigation.tab.legacy_hidden", { count: 1 }));
  });

  test("an Advanced tab is one list, whichever tabs its settings come from", async function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/legal": { common: ["tos_url"], advanced: ["faq_url"] },
      "about-your-site/site-admin": { advanced: ["svg_icon_subset"] },
    });
    const item = findAdminIaItem("site", "about-your-site");
    const tab = item.tabs.find((t) => t.advanced);
    const settings = tabSettings(item, tab);

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".form-kit__section-title").doesNotExist();
    assert.dom(".row.setting").exists({ count: 2 });
  });

  test("embeds today's page above the common settings, as a simple form", async function (assert) {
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
    assert.dom(".admin-feature-tab__page-embed").doesNotHaveClass("--form");
    assert.dom(".admin-settings-form [data-name='emoji_set']").exists();
    assert
      .dom(".admin-feature-tab__page-embed + * > .admin-settings-form")
      .includesText(i18n("admin.new_navigation.settings_form.groups.settings"));
    assert.dom(".row.setting").doesNotExist();
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("embeds a purpose-built form at the simple forms' width", async function (assert) {
    const item = { id: "embed-on-your-site" };
    const tab = { id: "crawlers", name: "Crawlers" };
    pretender.get("/admin/customize/embedding", () =>
      response({ embedding: { id: "default" }, embeddable_hosts: [] })
    );

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{hash}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-tab__page-embed").hasClass("--form");
  });

  test("Discourse ID's switch is the header's only", async function (assert) {
    const item = { id: "discourse-id" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = { form: ["enable_discourse_id"] };
    pretender.get("/admin/config/login-and-authentication/discourse-id", () =>
      response({ enabled: false, configured: true, stats: {} })
    );

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".discourse-id-admin").exists();
    assert.dom(".d-toggle-switch").doesNotExist();
    assert.dom(".admin-settings-form").doesNotExist();
  });
});
