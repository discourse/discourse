import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/site/tracking-and-seo/robots-txt";

function robotsTxt(needs, requests) {
  needs.pretender((server, helper) => {
    server.get("/admin/customize/robots", () =>
      helper.response({ robots_txt: "User-agent: *", overridden: false })
    );
    server.put("/admin/customize/robots.json", (request) => {
      requests.push(request.requestBody);
      return helper.response({ robots_txt: "Disallow: /", overridden: true });
    });
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - Robots.txt feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  robotsTxt(needs, []);

  test("today's robots.txt page stays", async function (assert) {
    await visit("/admin/customize/robots");

    assert.strictEqual(currentURL(), "/admin/customize/robots");
    assert.dom(".robots-txt-input").hasValue("User-agent: *");
    assert.dom(".admin-feature-tab").doesNotExist();
  });
});

acceptance("Admin - Robots.txt feature, new navigation on", function (needs) {
  const requests = [];

  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  robotsTxt(needs, requests);

  test("the Robots.txt tab edits robots.txt in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(".admin-feature-tab[data-tab-id='robots-txt'] .robots-txt-input")
      .hasValue("User-agent: *");

    await fillIn(".robots-txt-input", "Disallow: /");
    await click(".robots-txt-edit .btn-primary");

    assert.deepEqual(requests, ["robots_txt=Disallow%3A+%2F"]);
    assert.dom(".robots-txt-edit .overridden").exists();
  });

  test("today's robots.txt URL opens the tab", async function (assert) {
    await visit("/admin/customize/robots");

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab .robots-txt-input").exists();
  });
});
