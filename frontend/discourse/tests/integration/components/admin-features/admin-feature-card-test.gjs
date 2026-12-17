import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureCard from "discourse/admin/components/admin-feature-card";
import { findAdminIaItem } from "discourse/admin/lib/admin-ia-registry";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import {
  addAdminFeature,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";
import { stubSiteSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const SECTION = "talk-together";

// A feature as a plugin declares it, read back from the registry.
function feature(item, tabs) {
  addAdminFeature({
    section: SECTION,
    item: { icon: "gear", ...item },
    tabs,
  });
  return findAdminIaItem(SECTION, item.id);
}

const settingsTab = (id, settings = [`${id}_setting`]) => ({
  id,
  name: id,
  settings,
});

module("Integration | Component | AdminFeatureCard", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:current-user").set("admin", true);
    stubSiteSettings();
  });

  hooks.afterEach(() => resetAdminFeatures());

  test("shows the feature and its badges, and opens its page", async function (assert) {
    const item = feature(
      {
        id: "watched-words",
        name: "Watched words",
        description: "Block or replace words.",
        isNew: true,
        ai: true,
      },
      [settingsTab("settings")]
    );

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert.dom(".admin-feature-card__title").hasText("Watched words");
    assert
      .dom(".admin-feature-card__description")
      .hasText("Block or replace words.");
    assert.dom(".admin-feature-card__badge").exists({ count: 2 });
    assert
      .dom(".admin-feature-card__link")
      .hasAttribute("href", "/admin/features/talk-together/watched-words");
    assert
      .dom(".admin-feature-card__contents")
      .doesNotExist("one page has no contents to list");
  });

  test("a group of moderators' features doesn't badge each one", async function (assert) {
    const item = {
      id: "x",
      name: "X",
      icon: "gear",
      moderator: true,
      tabs: [{ id: "settings", name: "Settings", hasSettings: true }],
    };

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="moderation" />
        <AdminFeatureCard
          @hideModeratorBadge={{true}}
          @item={{item}}
          @sectionId="moderation"
        />
      </template>
    );

    assert.dom(".admin-feature-card__badge.--moderator").exists({ count: 1 });
  });

  test("a settings area lists up to four of its sections", async function (assert) {
    const item = feature(
      { id: "area", name: "Area" },
      ["a", "b", "c", "d", "e", "f"].map((id) => settingsTab(id))
    );

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert
      .dom(".admin-feature-card")
      .hasAttribute("data-feature-shape", "area");
    assert
      .dom(".admin-feature-card__content:not(.--more)")
      .exists({ count: 4 });
    assert
      .dom(".admin-feature-card__content.--more")
      .hasText(i18n("admin.new_navigation.card.more", { count: 2 }));
    assert
      .dom(".admin-feature-card__content:first-child a")
      .hasAttribute(
        "href",
        "/admin/features/talk-together/area#a",
        "a section is a place on the feature's page"
      );
    assert
      .dom(".admin-feature-card__link")
      .hasAttribute("href", "/admin/features/talk-together/area");
  });

  test("a feature without a switch is always on and counts its settings", async function (assert) {
    const item = feature({ id: "simple", name: "Simple" }, [
      settingsTab("settings", ["one", "two", "three"]),
    ]);

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert
      .dom(".admin-feature-card__status")
      .hasText(i18n("admin.new_navigation.card.always_on"));
    assert.dom(".admin-feature-card .admin-feature-toggle").doesNotExist();
    assert
      .dom(".admin-feature-card__destination")
      .hasText(i18n("admin.new_navigation.card.settings", { count: 3 }));
  });

  test("a feature with a switch shows it, and how many settings were changed", async function (assert) {
    stubSiteSettings({
      polls_enabled: { type: "bool", value: "true", default: "true" },
      polls_limit: { value: "5", default: "3" },
    });
    pretender.put("/admin/site_settings/polls_enabled", (request) => {
      assert.step(request.requestBody);
      return response({});
    });
    const item = feature(
      { id: "polls", name: "Polls", toggleSetting: "polls_enabled" },
      [settingsTab("settings", ["polls_enabled", "polls_limit", "polls_x"])]
    );
    const settings = this.owner.lookup("service:admin-feature-settings");
    await settings.load(["polls_enabled", "polls_limit", "polls_x"]);

    await render(
      <template>
        <DialogHolder />
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert
      .dom(".admin-feature-card__status .d-toggle-switch__checkbox")
      .hasAria("checked", "true");
    assert
      .dom(".admin-feature-card__status")
      .doesNotIncludeText(i18n("admin.new_navigation.card.always_on"));
    assert
      .dom(".admin-feature-card__destination")
      .hasText("3 settings · 1 changed", "the switch's setting is counted");

    await click(".admin-feature-card__status .d-toggle-switch__checkbox");
    await click(".dialog-footer .btn-danger");

    assert.verifySteps(["polls_enabled=false"]);
    assert
      .dom(".admin-feature-card__status .d-toggle-switch__checkbox")
      .hasAria("checked", "false");
    assert
      .dom(".admin-feature-card__destination")
      .hasText("3 settings · 2 changed", "turning it off is a change");
  });

  test("a switch the site doesn't have leaves the feature always on", async function (assert) {
    const item = feature(
      { id: "polls", name: "Polls", toggleSetting: "polls_enabled" },
      [settingsTab("settings", ["polls_enabled"])]
    );

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert
      .dom(".admin-feature-card__status")
      .hasText(i18n("admin.new_navigation.card.always_on"));
  });

  test("a feature each theme turns on says so", async function (assert) {
    const item = feature({ id: "banner", name: "Banner", perTheme: true }, [
      settingsTab("settings", []),
    ]);

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert
      .dom(".admin-feature-card__status")
      .hasText(i18n("admin.new_navigation.card.per_theme"));
  });

  test("a tool leads to its list, and lists its tabs", async function (assert) {
    const item = feature({ id: "links", name: "Links" }, [
      { id: "redirects", name: "Redirects", href: "/admin/redirects" },
      settingsTab("settings"),
    ]);

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert
      .dom(".admin-feature-card")
      .hasAttribute("data-feature-shape", "tool");
    assert
      .dom(".admin-feature-card__destination")
      .hasText(
        i18n("admin.new_navigation.card.manage", { name: "Redirects" }),
        "named after its one list"
      );
    assert
      .dom(".admin-feature-card__content")
      .exists({ count: 2 }, "its list, then Settings");
    assert
      .dom(".admin-feature-card__content:last-child a")
      .hasAttribute("href", "/admin/features/talk-together/links/settings");
    assert
      .dom(".admin-feature-card__link")
      .hasAttribute(
        "href",
        "/admin/features/talk-together/links",
        "the card opens the feature, not today's page"
      );
  });

  test("a tool with several lists is managed by its own name", async function (assert) {
    const item = feature({ id: "links", name: "Links" }, [
      { id: "redirects", name: "Redirects", href: "/admin/redirects" },
      { id: "aliases", name: "Aliases", href: "/admin/aliases" },
    ]);

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert
      .dom(".admin-feature-card__destination")
      .hasText(i18n("admin.new_navigation.card.manage", { name: "Links" }));
  });

  test("a product opens its own pages", async function (assert) {
    const item = feature({ id: "flows", name: "Flows", workspace: true }, [
      { id: "flows", name: "Flows", href: "/admin/plugins/flows" },
      settingsTab("settings"),
    ]);

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert
      .dom(".admin-feature-card")
      .hasAttribute("data-feature-shape", "product");
    assert
      .dom(".admin-feature-card__destination")
      .hasText(
        i18n("admin.new_navigation.card.open_product", { name: "Flows" })
      );
    assert
      .dom(".admin-feature-card__link")
      .hasAttribute("href", "/admin/plugins/flows");
    assert.dom(".admin-feature-card__contents").doesNotExist();
  });

  test("lists the settings it matched a filter through", async function (assert) {
    const item = feature({ id: "simple", name: "Simple" }, [
      settingsTab("settings"),
    ]);
    const matches = { names: ["Permalink normalizations", "Slug"], more: 2 };

    await render(
      <template>
        <AdminFeatureCard
          @item={{item}}
          @matches={{matches}}
          @sectionId="talk-together"
        />
      </template>
    );

    assert.dom(".admin-feature-card__match:not(.--more)").exists({ count: 2 });
    assert
      .dom(".admin-feature-card__match.--more")
      .hasText(i18n("admin.new_navigation.card.more", { count: 2 }));
  });

  test("moderators see no status for a feature with a switch", async function (assert) {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: false, moderator: true });
    const item = feature(
      { id: "polls", name: "Polls", toggleSetting: "polls_enabled" },
      [settingsTab("settings", ["polls_enabled"])]
    );

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="talk-together" />
      </template>
    );

    assert.dom(".admin-feature-card__status").hasNoText();
    assert
      .dom(".admin-feature-card__destination")
      .hasText(
        i18n("admin.new_navigation.card.manage", { name: "Polls" }),
        "nor a count of settings they can't read"
      );
  });

  test("shortcuts point at their canonical item", async function (assert) {
    const item = {
      id: "translation",
      name: "Translation",
      icon: "language",
      shortcut: true,
      canonicalSection: "member-experience",
      canonicalSectionName: "Member experience",
      canonicalItem: "localization",
      canonicalTab: "ai-translation",
    };

    await render(
      <template><AdminFeatureCard @item={{item}} @sectionId="ai" /></template>
    );

    assert
      .dom(".admin-feature-card.--shortcut .admin-feature-card__link")
      .hasAttribute(
        "href",
        "/admin/features/member-experience/localization/ai-translation"
      );
    assert.dom(".admin-feature-card__lives-in").hasText(
      i18n("admin.new_navigation.card.lives_in", {
        section: "Member experience",
      })
    );
    assert.dom(".admin-feature-card__footer").doesNotExist();
  });
});
