import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureTab from "discourse/admin/components/admin-feature-tab";
import { THRESHOLDS } from "discourse/admin/components/admin-heat-presets";
import {
  findAdminIaItem,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import { setPrefix } from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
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

  test("shows common settings as a simple form, with no link to All settings", async function (assert) {
    const item = { id: "interface-and-layout" };
    const tab = { id: "settings", name: "Settings", hasSettings: true };
    const settings = {
      common: ["logo"],
      advanced: ["logo_small"],
      legacy: ["old_logo"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-settings-form .admin-settings-form__card [data-name='logo']")
      .exists();
    assert.dom("[data-name='logo_small']").doesNotExist();
    assert
      .dom(".admin-settings-form .admin-config-area-card__title")
      .doesNotExist("the tab's settings need no heading of their own");
    assert.dom(".admin-site-settings").doesNotExist("not today's list");
    assert
      .dom(".admin-feature-tab a[href*='/admin/all-settings']")
      .doesNotExist("All settings is in the sidebar and the command center");
    assert
      .dom(".admin-feature-tab__bar")
      .doesNotExist("no switch, so no bar above the settings");
    assert
      .dom(".admin-feature-tab__legacy")
      .hasText(i18n("admin.new_navigation.tab.legacy_hidden", { count: 1 }));
  });

  test("a simple form also shows the tab's form-level settings, without the tab's switch", async function (assert) {
    const item = { id: "emoji-and-reactions" };
    const tab = { id: "gifs", name: "GIFs", hasSettings: true };
    const settings = {
      common: ["giphy_api_key"],
      form: ["enable_gifs", "giphy_rating"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-settings-form [data-name='giphy_api_key']").exists();
    assert
      .dom(".admin-settings-form [data-name='giphy_rating']")
      .exists("form-level setting");
    assert
      .dom(".admin-settings-form [data-name='enable_gifs']")
      .doesNotExist("the tab's switch already edits it");
  });

  test("a login provider's tab switches the provider on in its bar, so its form leaves that setting out", async function (assert) {
    this.owner.lookup("service:current-user").set("admin", true);
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) =>
      response({
        site_settings: requestedNames(queryParams).map((name) =>
          name === "enable_discord_logins"
            ? { ...setting(name), type: "bool", value: true }
            : setting(name)
        ),
      })
    );
    const item = { id: "social-login" };
    const tab = { id: "discord", name: "Discord", hasSettings: true };
    const settings = {
      common: ["enable_discord_logins", "discord_client_id", "discord_secret"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(
        ".admin-feature-tab__bar .admin-feature-toggle[data-setting='enable_discord_logins']"
      )
      .exists("the tab's switch edits the provider's enable setting");
    assert.dom(".admin-feature-toggle").exists({ count: 1 });
    assert.dom(".admin-settings-form [data-name='discord_client_id']").exists();
    assert
      .dom(".admin-settings-form [data-name='enable_discord_logins']")
      .doesNotExist("the switch already edits it");
  });

  test("an embedded page that isn't a form gets a simple form under it", async function (assert) {
    pretender.get("/admin/feature-summaries/mcp-server.json", () =>
      response({ status: { state: "on", label: "On" } })
    );
    const item = { id: "mcp-server" };
    const tab = { id: "overview", name: "Overview", overview: true };
    const settings = {
      common: ["mcp_server_enabled", "mcp_server_max_results"],
      form: ["mcp_server_rate_limit"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-overview__status").hasText("On");
    assert
      .dom(".admin-settings-form [data-name='mcp_server_max_results']")
      .exists();
    assert
      .dom(".admin-settings-form [data-name='mcp_server_rate_limit']")
      .exists("form-level setting");
    assert
      .dom("[data-name='mcp_server_enabled']")
      .doesNotExist("the feature's switch already edits it");
  });

  test("a tab's declared groups are named cards in order, its other settings last", async function (assert) {
    const item = { id: "spam" };
    const tab = {
      id: "settings",
      name: "Settings",
      hasSettings: true,
      groups: [
        {
          id: "new_accounts",
          settings: ["max_new_accounts_per_registration_ip"],
        },
        { id: "links", settings: ["newuser_spam_host_threshold"] },
      ],
    };
    const settings = {
      common: [
        "hide_post_sensitivity",
        "newuser_spam_host_threshold",
        "max_new_accounts_per_registration_ip",
      ],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    const cards = [...document.querySelectorAll(".admin-settings-form__card")];
    assert.deepEqual(
      cards.map((card) => [
        card
          .querySelector(".admin-config-area-card__title")
          ?.textContent.trim(),
        [
          ...new Set(
            [...card.querySelectorAll("[data-name]")].map((f) => f.dataset.name)
          ),
        ],
      ]),
      [
        [
          i18n("admin.new_navigation.settings_form.groups.new_accounts"),
          ["max_new_accounts_per_registration_ip"],
        ],
        [
          i18n("admin.new_navigation.settings_form.groups.links"),
          ["newuser_spam_host_threshold"],
        ],
        [undefined, ["hide_post_sensitivity"]],
      ]
    );
    assert.dom(".admin-config-area-card__toggle-button").doesNotExist();
  });

  test("About your site's cards render their settings with their own fields", async function (assert) {
    const requested = [];
    const TYPES = {
      about_page_extra_groups: "group_list",
      about_page_hidden_groups: "group_list",
      about_page_extra_groups_initial_members: "integer",
      site_contact_group_name: "group",
      site_contact_username: "username",
    };
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
      requested.push(...requestedNames(queryParams));
      return response({
        site_settings: requestedNames(queryParams).map((name) => ({
          ...setting(name),
          type: TYPES[name] ?? "string",
          choices: [],
        })),
      });
    });
    const item = findAdminIaItem("site", "about-your-site");
    const community = item.tabs.find((t) => t.id === "community");
    const organization = item.tabs.find((t) => t.id === "organization");
    const settings = {
      common: ["title", "site_description", "short_site_description"],
      form: ["about_page_extra_groups", "about_page_hidden_groups"],
    };

    await render(
      <template>
        <AdminFeatureTab
          @item={{item}}
          @settings={{settings}}
          @tab={{community}}
        />
      </template>
    );

    assert.true(requested.includes("extended_site_description"));
    assert.true(requested.includes("about_banner_image"));
    assert
      .dom("[data-group='about'] [data-name='extended_site_description']")
      .exists("the card's markdown editor");
    assert
      .dom("[data-group='about'] [data-name='about_banner_image']")
      .exists();
    assert
      .dom(
        "[data-group='team'] [data-name='about_page_extra_groups'] .group-chooser"
      )
      .exists();
    assert
      .dom("[data-group='team'] [data-name='about_page_hidden_groups']")
      .exists("a setting the card has no field for keeps its own");

    await render(
      <template>
        <AdminFeatureTab
          @item={{item}}
          @settings={{settings}}
          @tab={{organization}}
        />
      </template>
    );

    assert
      .dom("[data-group='your_organization'] [data-name='company_name']")
      .exists();
    assert.dom("[data-group='contact'] [data-name='community_owner']").exists();
    assert
      .dom(
        "[data-group='contact'] [data-name='site_contact_group_name'] .group-chooser"
      )
      .exists();
  });

  test("a simple form under an embedded list is headed Settings and ends with the plugins' outlet", async function (assert) {
    withPluginApi((api) =>
      api.renderInOutlet(
        "admin-feature-tab-after-settings",
        <template>
          <span class="test-after-settings">{{@outletArgs.tab.id}}</span>
        </template>
      )
    );
    pretender.get("/admin/permalinks.json", () => response([]));
    const item = { id: "tracking-and-seo" };
    const tab = { id: "permalinks", name: "Permalinks", hasSettings: true };
    const settings = { common: ["permalink_normalizations"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-tab__page-embed").exists();
    assert
      .dom("[data-group='settings'] .admin-config-area-card__title")
      .hasText(i18n("admin.new_navigation.settings_form.groups.settings"));
    assert
      .dom("[data-group='settings'] [data-name='permalink_normalizations']")
      .exists();
    assert
      .dom(".admin-settings-form .test-after-settings")
      .hasText("permalinks", "the outlet gets the tab");
  });

  test("a purpose-built form keeps today's list of the common settings under it", async function (assert) {
    pretender.get("/admin/config/welcome-banner/themes-with-setting.json", () =>
      response({ themes: [] })
    );
    pretender.get("/admin/customize/site_texts/:id", (request) => {
      const id = request.params.id.replace(/\.json$/, "");
      return response({ site_text: { id, value: "" } });
    });
    const item = { id: "interface-and-layout" };
    const tab = {
      id: "welcome-banner",
      name: "Welcome banner",
      hasSettings: true,
      route: "adminConfig.adminWelcomeBanner",
    };
    const settings = {
      common: ["welcome_banner_location"],
      form: ["welcome_banner_page_visibility"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-tab__page-embed form").exists();
    assert.dom(".admin-settings-form").doesNotExist();
    assert.dom("[data-setting='welcome_banner_location']").exists();
    assert
      .dom("[data-setting='welcome_banner_page_visibility']")
      .doesNotExist("its form edits it");
  });

  test("an Advanced tab lists the feature's other settings as one dense list", async function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/community": { common: ["title"], form: ["extra"] },
      "about-your-site/legal": { common: ["tos_url"], advanced: ["faq_url"] },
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

    assert.dom(".admin-settings-form").doesNotExist("not a simple form");
    assert.dom(".row.setting").exists({ count: 2 });
    assert.dom(".row.setting[data-setting='faq_url']").exists();
    assert.dom(".row.setting[data-setting='svg_icon_subset']").exists();
    assert.dom(".row.setting .form-kit.--horizontal").exists("FormKit rows");
    assert.dom(".form-kit__section-title").doesNotExist("no subsections");
    assert
      .dom(".admin-feature-tab__legacy")
      .hasText(i18n("admin.new_navigation.tab.legacy_hidden", { count: 1 }));
  });

  test("About your site's other tabs leave their advanced settings to its Advanced tab", async function (assert) {
    PreloadStore.store("adminTabSettings", {
      "about-your-site/site-admin": {
        common: ["global_notice"],
        advanced: ["svg_icon_subset"],
      },
    });
    const item = findAdminIaItem("site", "about-your-site");
    const tab = item.tabs.find((t) => t.id === "site-admin");
    const settings = tabSettings(item, tab);

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-settings-form [data-name='global_notice']").exists();
    assert.dom("[data-name='svg_icon_subset']").doesNotExist();
    assert.dom("[data-setting='svg_icon_subset']").doesNotExist();
  });

  test("has no legacy note when the tab has no legacy settings", async function (assert) {
    const item = { id: "branding" };
    const tab = { id: "logo", name: "Logo", hasSettings: true };
    const settings = { common: ["logo"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-settings-form [data-name='logo']").exists();
    assert.dom(".admin-feature-tab__legacy").doesNotExist();
  });

  test("a tab whose page edits its settings shows the page instead of the list", async function (assert) {
    const item = { id: "branding" };
    const tab = {
      id: "fonts",
      name: "Fonts",
      hasSettings: true,
      route: "adminConfig.fonts",
    };
    const settings = {
      common: ["base_font", "heading_font", "default_text_size"],
    };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-tab__page-embed .admin-fonts-form").exists();
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert.dom("[data-setting]").doesNotExist();
  });

  test("a replaces_page tab stands in for its route's page: its settings, no button to it", async function (assert) {
    const item = { id: "example-feature" };
    const tab = {
      id: "example",
      name: "Example",
      hasSettings: true,
      route: "adminPlugins.show.example",
      routeModels: ["example-plugin"],
      replacesPage: true,
    };
    const settings = { common: ["example_allowed_groups"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");
    assert
      .dom(".admin-settings-form [data-name='example_allowed_groups']")
      .exists("its settings as a simple form");
  });

  test("Discussion's Advanced tab leads with the heat presets", async function (assert) {
    const item = { id: "discussion" };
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

  test("Discourse ID's switch is on its card only", async function (assert) {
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

    assert.dom(".discourse-id-admin .d-toggle-switch").exists();
    assert.dom(".admin-settings-form").doesNotExist();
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

  test("a tab whose page is elsewhere, opened directly, links to it", async function (assert) {
    setPrefix("/forum");
    const item = { id: "example-feature" };
    const tab = { id: "reports", name: "Reports", href: "/admin/reports" };
    const settings = {};

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-feature-tab__page")
      .hasAttribute("href", "/forum/admin/reports");
  });

  test("a link_card tab opens its page from a card, its settings following", async function (assert) {
    const item = { id: "example-feature" };
    const tab = {
      id: "example",
      name: "Example",
      hasSettings: true,
      linkCard: {
        href: "/example",
        description: "admin.new_navigation.setup_wizard.description",
        label: "admin.new_navigation.setup_wizard.open",
      },
    };
    const settings = { common: ["example_allowed_groups"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-feature-link-card .admin-config-area-card__title")
      .hasText("Example");
    assert
      .dom(".admin-feature-link-card a.btn")
      .hasAttribute("href", "/example")
      .hasText(i18n("admin.new_navigation.setup_wizard.open"));
    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");
    assert
      .dom(".admin-settings-form [data-name='example_allowed_groups']")
      .exists("the tab's settings follow as a simple form");
  });

  test("an upcoming_change tab switches its change on a card", async function (assert) {
    pretender.get("/admin/config/upcoming-changes", () =>
      response({
        upcoming_changes: [
          {
            setting: "discourse_rewind_enabled",
            humanized_name: "Discourse rewind enabled",
            description: "A yearly recap.",
            value: false,
            upcoming_change: {
              enabled_for: "no_one",
              allow_enabled_for: ["logged_in_users"],
              learn_more_url: "https://meta.discourse.org/t/-/418257",
            },
          },
        ],
      })
    );
    const item = { id: "anniversaries" };
    const tab = {
      id: "rewind",
      name: "Rewind",
      upcomingChange: "discourse_rewind_enabled",
    };
    const settings = {};

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-feature-upcoming-change .admin-config-area-card__title")
      .hasText("Rewind");
    assert
      .dom(".admin-feature-upcoming-change__toggle")
      .hasAria("checked", "false");
    assert.dom(".admin-feature-upcoming-change__learn-more").exists();
    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");
    assert
      .dom(".admin-feature-tab")
      .doesNotIncludeText(i18n("admin.settings.not_found"));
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
    const settings = { common: ["example_allowed_groups"] };

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert
      .dom(".admin-feature-upcoming-change .admin-config-area-card__title")
      .hasText("Example enabled");
    assert
      .dom(".admin-settings-form [data-name='example_allowed_groups']")
      .exists("the tab's settings follow as a simple form");
  });

  test("Setup wizard's tabs open the wizards from cards", async function (assert) {
    setPrefix("/forum");
    this.owner
      .lookup("service:current-user")
      .set("can_run_design_wizard", true);
    const item = { id: "setup-wizard" };
    const setupTab = {
      id: "setup-wizard",
      name: "Setup wizard",
      href: "/wizard",
      linkCard: {
        href: "/wizard",
        description: "admin.new_navigation.setup_wizard.description",
        label: "admin.new_navigation.setup_wizard.open",
      },
    };
    const designTab = { id: "design-wizard", name: "Design wizard" };
    const settings = {};

    await render(
      <template>
        <AdminFeatureTab
          @item={{item}}
          @settings={{settings}}
          @tab={{setupTab}}
        />
        <AdminFeatureTab
          @item={{item}}
          @settings={{settings}}
          @tab={{designTab}}
        />
      </template>
    );

    assert
      .dom("[data-tab-id='setup-wizard'] .admin-feature-link-card a")
      .hasAttribute("href", "/forum/wizard");
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(
        "[data-tab-id='design-wizard'] .admin-feature-link-card .admin-design-wizard-launch__button"
      )
      .exists();
    assert
      .dom(
        "[data-tab-id='design-wizard'] .admin-feature-link-card .admin-config-area-card__title"
      )
      .hasText("Design wizard");
  });

  test("an Overview tab shows the feature's summary instead of today's page", async function (assert) {
    pretender.get("/admin/feature-summaries/mcp-server.json", () =>
      response({ status: { state: "on", label: "On" } })
    );
    const item = { id: "mcp-server" };
    const tab = {
      id: "overview",
      name: "Overview",
      overview: true,
      route: "adminConfig.mcp.index",
    };
    const settings = {};

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-overview__status").hasText("On");
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("a tab without an Overview loads no summary", async function (assert) {
    let requested = false;
    pretender.get("/admin/feature-summaries/:id", () => {
      requested = true;
      return response({});
    });
    const item = { id: "all-settings" };
    const tab = { id: "settings", name: "Settings", route: "adminAllSettings" };
    const settings = {};

    await render(
      <template>
        <AdminFeatureTab @item={{item}} @settings={{settings}} @tab={{tab}} />
      </template>
    );

    assert.dom(".admin-feature-overview").doesNotExist();
    assert.dom(".admin-feature-tab__page").exists();
    assert.false(requested);
  });
});
