import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { visibleAdminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { adminPageRedirectTarget } from "discourse/admin/lib/admin-page-redirects";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const GENERAL = "/admin/features/site/about-your-site/general";
const SITE_ADMIN = "/admin/features/site/about-your-site/site-admin";
const SETTINGS = ["title", "site_description"];

acceptance(
  "Admin - About your site feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    needs.pretender((server, helper) => {
      server.get("/admin/features/registry.json", () =>
        helper.response({
          adminFeatures: { features: [], tabs: [], redirects: [] },
          adminTabSettings: {
            "about-your-site/general": { common: SETTINGS },
            "about-your-site/site-admin": { common: SETTINGS },
          },
        })
      );
      server.get("/admin/config/site_settings.json", () =>
        helper.response({
          site_settings: SETTINGS.map((setting) => ({
            setting,
            value: "",
            default: "",
            type: "string",
            category: "required",
          })),
        })
      );
    });

    test("the General tab shows its settings, with no button to today's page", async function (assert) {
      await visit(GENERAL);

      assert.strictEqual(currentURL(), GENERAL);
      assert.dom("[data-setting='title']").exists();
      assert
        .dom(".admin-feature-tab__page")
        .doesNotExist("no button to today's page, which opens this tab");
    });

    test("the Site admin tab has no button to today's page", async function (assert) {
      await visit(SITE_ADMIN);

      assert.strictEqual(currentURL(), SITE_ADMIN);
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("today's About page opens the General tab", async function (assert) {
      await visit("/admin/config/about");

      assert.strictEqual(currentURL(), GENERAL);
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
