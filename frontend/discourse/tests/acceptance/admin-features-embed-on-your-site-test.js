import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const FEATURE = "/admin/features/developers/embed-on-your-site";
const HOSTS = `${FEATURE}/hosts`;

function embedding(needs) {
  let hosts;

  needs.hooks.beforeEach(() => {
    hosts = [{ id: 5, host: "blog.example.com", category_id: 1, tags: [] }];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/customize/embedding", () =>
      helper.response({
        embedding: {
          id: "default",
          allowed_embed_selectors: "article",
          embed_by_username: "system",
          embeddable_host_ids: hosts.map((host) => host.id),
        },
        embeddable_hosts: hosts,
        __rest_serializer: "1",
      })
    );
    server.post("/admin/embeddable_hosts", (request) => {
      const created = helper.parsePostData(request.requestBody).embeddable_host;
      const host = { id: 6, host: created.host, category_id: 1, tags: [] };
      hosts.push(host);
      return helper.response({ embeddable_host: host });
    });
    server.put("/admin/embeddable_hosts/:id", (request) => {
      const updated = helper.parsePostData(request.requestBody).embeddable_host;
      const host = hosts.find((h) => h.id === Number(request.params.id));
      host.host = updated.host;
      return helper.response({ embeddable_host: host });
    });
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

acceptance(
  "Admin - Embed on your site feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    embedding(needs);

    test("a host's pages stay at today's URLs", async function (assert) {
      await visit("/admin/customize/embedding");

      assert.strictEqual(currentURL(), "/admin/customize/embedding");
      assert.dom(".admin-feature-tab").doesNotExist();

      await click(".admin-embeddable-host-item__edit");

      assert.strictEqual(currentURL(), "/admin/customize/embedding/5");
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

      await click(".back-button");

      assert.strictEqual(currentURL(), "/admin/customize/embedding");
    });

    test("the pages under the feature tab are not found", async function (assert) {
      await visit(`${HOSTS}/5`);

      assert.dom(".page-not-found").exists();
      assert.dom(".admin-embedding-host-form").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Embed on your site feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    embedding(needs);

    test("the Hosts, Posts & topics and Crawlers tabs show today's pages in place", async function (assert) {
      await visit(HOSTS);

      assert.strictEqual(currentURL(), HOSTS);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(".admin-feature-tab .d-table__cell.--overview")
        .hasText("blog.example.com");

      await visit(`${FEATURE}/posts-and-topics`);

      assert.form().field("embed_by_username").exists();

      await visit(`${FEATURE}/crawlers`);

      assert.form().field("allowed_embed_selectors").hasValue("article");
    });

    test("a host opens under the tab, and saving returns to it", async function (assert) {
      await visit(HOSTS);
      await click(".admin-embeddable-host-item__edit");

      assert.strictEqual(currentURL(), `${HOSTS}/5`);
      assert.deepEqual(
        crumbs(),
        ["Admin", "Developer", "Embed on your site", "Hosts"],
        "the feature's trail leads to the tab"
      );
      assert.form().field("host").hasValue("blog.example.com");

      await formKit().field("host").fillIn("news.example.com");
      await formKit().submit();

      assert.strictEqual(currentURL(), HOSTS, "saving returns to the tab");
      assert
        .dom(".admin-feature-tab .d-table__cell.--overview")
        .hasText("news.example.com");
    });

    test("a new host opens under the tab and shows in the list after saving", async function (assert) {
      await visit(HOSTS);
      await click(".admin-embedding__header-add-host");

      assert.strictEqual(currentURL(), `${HOSTS}/new`);

      await click(".back-button");

      assert.strictEqual(currentURL(), HOSTS, "back is the tab");

      await click(".admin-embedding__header-add-host");
      await formKit().field("host").fillIn("docs.example.com");
      await formKit().submit();

      assert.strictEqual(currentURL(), HOSTS);
      assert
        .dom(".admin-feature-tab .d-table__cell.--overview")
        .exists({ count: 2 });
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/customize/embedding");

      assert.strictEqual(currentURL(), HOSTS);

      await visit("/admin/customize/embedding/5");

      assert.strictEqual(currentURL(), `${HOSTS}/5`);

      await visit("/admin/customize/embedding/new");

      assert.strictEqual(currentURL(), `${HOSTS}/new`);
    });
  }
);
