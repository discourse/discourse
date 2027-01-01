import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { adminPageRedirectTarget } from "discourse/admin/lib/admin-page-redirects";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const COMMUNITY = "/admin/features/site/about-your-site/community";
const ORGANIZATION = "/admin/features/site/about-your-site/organization";
const SITE_ADMIN = "/admin/features/site/about-your-site/site-admin";
const SETTINGS = ["title", "site_description"];
const ORGANIZATION_SETTINGS = ["company_name", "contact_email"];

acceptance(
  "Admin - About your site feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    needs.pretender((server, helper) => {
      server.get("/admin/features/registry.json", () =>
        helper.response({
          adminFeatures: {
            redirects: [
              {
                from: "/admin/features/site/about-your-site/old-tab",
                to: ORGANIZATION,
              },
            ],
          },
          adminTabSettings: {
            "about-your-site/community": { common: SETTINGS },
            "about-your-site/organization": { common: ORGANIZATION_SETTINGS },
            "about-your-site/site-admin": { common: SETTINGS },
          },
        })
      );
      server.get("/admin/config/site_settings.json", () =>
        helper.response({
          site_settings: [...SETTINGS, ...ORGANIZATION_SETTINGS].map(
            (setting) => ({
              setting,
              value: "",
              default: "",
              type: "string",
              category: "required",
            })
          ),
        })
      );
    });

    test("the Community tab shows its settings, with no button to today's page", async function (assert) {
      await visit(COMMUNITY);

      assert.strictEqual(currentURL(), COMMUNITY);
      assert
        .dom(".admin-settings-form [data-group='about'] [data-name='title']")
        .exists();
      assert
        .dom(".admin-settings-form [data-name='company_name']")
        .doesNotExist();
      assert
        .dom(".admin-feature-tab__page")
        .doesNotExist("no button to today's page, which opens this tab");
    });

    test("the Organization tab shows who runs the site and how to reach them", async function (assert) {
      await visit(ORGANIZATION);

      assert.strictEqual(currentURL(), ORGANIZATION);
      assert
        .dom(
          ".admin-settings-form [data-group='your_organization'] [data-name='company_name']"
        )
        .exists();
      assert
        .dom(
          ".admin-settings-form [data-group='contact'] [data-name='contact_email']"
        )
        .exists();
      assert.dom(".admin-settings-form [data-name='title']").doesNotExist();
    });

    test("the Organization tab's cards are static, not collapsible", async function (assert) {
      await visit(ORGANIZATION);

      assert
        .dom(".admin-settings-form .admin-settings-form__card")
        .exists({ count: 2 });
      assert
        .dom(".admin-feature-tab .admin-config-area-card__toggle-button")
        .doesNotExist("groups on a feature tab are static");
    });

    test("the old General tab opens Community", async function (assert) {
      await visit("/admin/features/site/about-your-site/general");

      assert.strictEqual(currentURL(), COMMUNITY);
    });

    test("a tab that's gone follows the redirect map", async function (assert) {
      await visit("/admin/features/site/about-your-site/old-tab");

      assert.strictEqual(currentURL(), ORGANIZATION);
    });

    test("a tab that's gone and not in the map opens the feature", async function (assert) {
      await visit("/admin/features/site/about-your-site/no-such-tab");

      assert.strictEqual(currentURL(), COMMUNITY);
    });

    test("the Site admin tab has no button to today's page", async function (assert) {
      await visit(SITE_ADMIN);

      assert.strictEqual(currentURL(), SITE_ADMIN);
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("today's About page opens the Community tab", async function (assert) {
      await visit("/admin/config/about");

      assert.strictEqual(currentURL(), COMMUNITY);
    });

    test("no tab links to a page that opens the same tab", async function (assert) {
      await visit("/admin/features");
      const router = this.owner.lookup("service:router");
      const user = { admin: true };

      const loops = visibleAdminIaSections(user).flatMap((section) =>
        section.items
          .filter((item) => !item.shortcut)
          .flatMap((item) =>
            item.tabs
              .filter((tab) => tab.route && !adminIaForm(item, tab)?.embedsPage)
              .filter((tab) => {
                const path = `/admin/features/${section.id}/${item.id}/${tab.id}`;
                const url = router.urlFor(
                  tab.route,
                  ...(tab.routeModels ?? [])
                );
                const target = adminPageRedirectTarget(url, user, router);
                return target?.split("?")[0] === path;
              })
              .map((tab) => `${item.id}/${tab.id}`)
          )
      );

      assert.deepEqual(loops, []);
    });
  }
);
