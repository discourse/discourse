import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureCard from "discourse/admin/components/admin-feature-card";
import { findAdminIaItem } from "discourse/admin/lib/admin-ia-registry";
import {
  addAdminFeature,
  stubSiteSettings,
} from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const settingsTab = (id) => ({ id, name: id, hasSettings: true });

module("Integration | Component | AdminFeatureCard", function (hooks) {
  setupRenderingTest(hooks);

  test("shows the item, its badges and up to four tabs", async function (assert) {
    const item = {
      id: "watched-words",
      name: "Watched words",
      icon: "eye",
      description: "Block or replace words.",
      isNew: true,
      ai: true,
      tabs: ["a", "b", "c", "d", "e", "f"].map(settingsTab),
    };

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="moderation" />
      </template>
    );

    assert.dom(".admin-feature-card__title").hasText("Watched words");
    assert
      .dom(".admin-feature-card__description")
      .hasText("Block or replace words.");
    assert.dom(".admin-feature-card__badge").exists({ count: 2 });
    assert.dom(".admin-feature-card__tab").exists({ count: 6 }, "every tab");
    assert
      .dom(".admin-feature-card__link")
      .hasAttribute("href", "/admin/features/watched-words/a");
    assert
      .dom(".admin-feature-card__tab:first-child a")
      .hasAttribute("href", "/admin/features/watched-words/a");
  });

  test("a group of moderators' features doesn't badge each one", async function (assert) {
    this.currentUser.admin = true;
    const item = {
      id: "x",
      name: "X",
      icon: "gear",
      moderator: true,
      tabs: [settingsTab("settings")],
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

    assert.dom(".admin-feature-moderator-badge").exists({ count: 1 });
  });

  test("hides tab chips for single-tab items", async function (assert) {
    const item = {
      id: "x",
      name: "X",
      icon: "gear",
      tabs: [settingsTab("settings")],
    };

    await render(
      <template><AdminFeatureCard @item={{item}} @sectionId="s" /></template>
    );

    assert.dom(".admin-feature-card__tabs").doesNotExist();
  });

  test("goes straight to today's page when the first tab is a page elsewhere", async function (assert) {
    const item = {
      id: "developer",
      name: "Developer",
      icon: "code",
      tabs: [{ id: "error-logs", name: "Error logs", href: "/logs" }],
    };

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="developers" />
      </template>
    );

    assert.dom(".admin-feature-card__link").hasAttribute("href", "/logs");
    assert
      .dom(".admin-feature-card__shortcut")
      .exists("its arrow says it leaves the admin");
  });

  test("has no arrow when the first tab shows that page in the admin", async function (assert) {
    const item = findAdminIaItem("spaces", "tags");

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="community" />
      </template>
    );

    assert
      .dom(".admin-feature-card__link")
      .hasAttribute("href", "/admin/features/tags/tags");
    assert.dom(".admin-feature-card__shortcut").doesNotExist();
  });

  test("the AI badge marks AI features outside the AI page", async function (assert) {
    const item = {
      id: "posts-triage",
      name: "Posts triage",
      icon: "filter",
      ai: true,
      tabs: [{ id: "settings", name: "Settings", hasSettings: true }],
    };

    await render(
      <template><AdminFeatureCard @item={{item}} @sectionId="ai" /></template>
    );
    assert.dom(".admin-feature-card__badge.--ai").doesNotExist();

    await render(
      <template><AdminFeatureCard @item={{item}} @sectionId="site" /></template>
    );
    assert.dom(".admin-feature-card__badge.--ai").exists();
  });

  test("a placeholder feature says it's coming soon", async function (assert) {
    const item = {
      id: "invites",
      name: "Invites",
      icon: "paper-plane",
      tabs: [{ id: "invites", name: "Invites", stub: true }],
    };

    await render(
      <template>
        <AdminFeatureCard @item={{item}} @sectionId="members" />
      </template>
    );

    assert
      .dom(".admin-feature-card__badge.--soon")
      .hasText(i18n("admin.new_navigation.tab.coming_soon"));
  });

  test("shortcuts point at their canonical item", async function (assert) {
    const item = {
      id: "translation",
      name: "Translation",
      icon: "language",
      shortcut: true,
      canonicalSection: "site",
      canonicalSectionName: "Member experience",
      canonicalItem: "localization",
      canonicalTab: "ai-translation",
    };

    await render(
      <template><AdminFeatureCard @item={{item}} @sectionId="ai" /></template>
    );

    assert
      .dom(".admin-feature-card.--shortcut .admin-feature-card__link")
      .hasAttribute("href", "/admin/features/localization/ai-translation");
    assert.dom(".admin-feature-card__lives-in").hasText(
      i18n("admin.new_navigation.card.lives_in", {
        section: "Member experience",
      })
    );
  });

  test("a shortcut within its own section is a card like the rest", async function (assert) {
    const item = {
      id: "whats-new",
      name: "What's new",
      icon: "gift",
      shortcut: true,
      canonicalItem: "updates",
      canonicalTab: "what-s-new",
    };

    await render(
      <template><AdminFeatureCard @item={{item}} @sectionId="site" /></template>
    );

    assert
      .dom(".admin-feature-card__link")
      .hasAttribute("href", "/admin/features/updates/what-s-new");
    assert.dom(".admin-feature-card").doesNotHaveClass("--shortcut");
    assert.dom(".admin-feature-card__shortcut").doesNotExist();
  });

  test("skips a tab that only sets the feature up once it's on and set up", async function (assert) {
    this.currentUser.admin = true;
    addAdminFeature({
      section: "ai",
      item: {
        id: "foo",
        name: "Foo",
        toggleSetting: "foo_enabled",
        setupFeature: "badges",
      },
      tabs: [{ id: "setup" }, { id: "list", name: "List" }],
    });
    const item = findAdminIaItem("ai", "foo");
    assert.strictEqual(
      item.tabs[0].name,
      i18n("admin.new_navigation.tab.setup_name")
    );
    const opens = async (value, needs_setup) => {
      stubSiteSettings([{ setting: "foo_enabled", value, type: "bool" }]);
      pretender.get("/admin/features/setup.json", () =>
        response({ needs_setup })
      );
      const toggles = this.owner.lookup("service:admin-feature-toggles");
      await toggles.load();
      await toggles.saved({ foo_enabled: value });
      await render(<template><AdminFeatureCard @item={{item}} /></template>);
      return document
        .querySelector(".admin-feature-card__link")
        .getAttribute("href");
    };

    assert.strictEqual(await opens(false, {}), "/admin/features/foo/setup");
    assert.strictEqual(await opens(true, {}), "/admin/features/foo/list");
    assert.strictEqual(
      await opens(true, { foo_enabled: "Turn Badges on." }),
      "/admin/features/foo/setup",
      "it lost what it needs"
    );
  });

  test("says when a feature is off or needs setup, without a switch", async function (assert) {
    this.currentUser.admin = true;
    stubSiteSettings(
      ["enable_discord_logins", "enable_github_logins", "enable_badges"].map(
        (setting) => ({
          setting,
          value: setting === "enable_badges",
          type: "bool",
        })
      )
    );
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: { enable_github_logins: "Set the client ID." } })
    );
    const statusOf = async (section, id) => {
      const item = findAdminIaItem(section, id);
      await render(<template><AdminFeatureCard @item={{item}} /></template>);
      assert.dom(".d-toggle-switch").doesNotExist();
      return document.querySelector(".--status")?.textContent.trim();
    };

    assert.strictEqual(await statusOf("social-logins", "discord-login"), "Off");
    assert.strictEqual(
      await statusOf("social-logins", "github-login"),
      "Needs setup"
    );
    assert.dom(".--status").hasAttribute("title", "Set the client ID.");
    assert.dom(".--status").hasClass("--neutral", "as quiet as Off");
    assert.strictEqual(await statusOf("engagement", "badges"), undefined);
  });

  test("a shortcut says when the part it opens is off, until that's switched", async function (assert) {
    this.currentUser.admin = true;
    const item = {
      id: "translation",
      name: "Translation",
      icon: "language",
      shortcut: true,
      canonicalItem: "localization",
      canonicalTab: "languages",
      statusSetting: "ai_translation_enabled",
    };
    stubSiteSettings([
      { setting: "ai_translation_enabled", value: false, type: "bool" },
    ]);

    await render(<template><AdminFeatureCard @item={{item}} /></template>);
    assert.dom(".--status").hasText("Off");

    this.owner
      .lookup("service:admin-feature-toggles")
      .saved({ ai_translation_enabled: true });
    await settled();
    assert.dom(".--status").doesNotExist();
  });
});
