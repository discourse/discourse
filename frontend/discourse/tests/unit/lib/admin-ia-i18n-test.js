import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/admin/lib/admin-ia-i18n";
import { resetAdminFeatures } from "discourse/admin/lib/admin-ia-plugin-features";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { adminIaMapSections } from "discourse/admin/lib/admin-ia-sections";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import I18n from "discourse-i18n";

module("Unit | Lib | admin IA i18n", function (hooks) {
  setupTest(hooks);

  hooks.afterEach(() => resetAdminFeatures());

  test("names and descriptions come from the registry strings", function (assert) {
    const section = localizeAdminIaSection({ id: "site" });
    const item = localizeAdminIaItem({
      id: "about-your-site",
      tabs: [{ id: "site-admin" }],
    });

    assert.strictEqual(section.name, "Site");
    assert.strictEqual(item.name, "About your site");
    assert.true(item.description.length > 0);
    assert.strictEqual(item.tabs[0].name, "Site admin");
  });

  test("strings the site's language lacks are in English", function (assert) {
    const { locale, translations } = I18n;
    I18n.locale = "fr";
    I18n.translations = {
      ...translations,
      fr: {
        js: {
          admin: {
            new_navigation: {
              registry: { items: { about_your_site: { name: "À propos" } } },
            },
          },
        },
      },
    };

    try {
      const item = localizeAdminIaItem({
        id: "about-your-site",
        tabs: [{ id: "site-admin" }],
      });

      assert.strictEqual(localizeAdminIaSection({ id: "site" }).name, "Site");
      assert.strictEqual(item.name, "À propos");
      assert.true(item.description.length > 0);
      assert.strictEqual(item.tabs[0].name, "Site admin");
    } finally {
      I18n.locale = locale;
      I18n.translations = translations;
    }
  });

  test("strings a plugin passes win", function (assert) {
    const item = localizeAdminIaItem({
      id: "polls",
      name: "Polls",
      tabs: [{ id: "settings", name: "Poll settings" }],
    });

    assert.strictEqual(item.name, "Polls");
    assert.strictEqual(item.tabs[0].name, "Poll settings");
  });

  test("shortcuts name the section they live in", function (assert) {
    addAdminFeature({
      section: "ai",
      item: {
        id: "translation",
        name: "Translation",
        icon: "language",
        shortcut: true,
        canonicalItem: "localization",
        canonicalSection: "site",
        canonicalTab: "ai-translation",
      },
      tabs: [],
    });
    const ai = adminIaSections().find((s) => s.id === "ai");
    const shortcut = ai.items.find((i) => i.id === "translation");

    assert.strictEqual(shortcut.canonicalSectionName, "Site");
  });

  test("every section, item and tab has a name string", function (assert) {
    const missing = [];
    for (const section of adminIaMapSections()) {
      if (localizeAdminIaSection({ id: section.id }).name === section.id) {
        missing.push(section.id);
      }
      for (const item of section.items) {
        const localized = localizeAdminIaItem({ id: item.id, tabs: item.tabs });
        if (localized.name === item.id) {
          missing.push(item.id);
        }
        localized.tabs
          ?.filter((tab) => tab.name === tab.id)
          .forEach((tab) => missing.push(`${item.id}/${tab.id}`));
      }
    }

    assert.deepEqual(missing, []);
  });
});
