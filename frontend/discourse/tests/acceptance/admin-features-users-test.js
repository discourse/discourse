import { click, currentURL, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB_URL = "/admin/features/members/users/all-users";
const LISTS = ["active", "new", "staff", "bots"];

function usersLists(needs, requests) {
  needs.pretender((server, helper) => {
    for (const list of LISTS) {
      server.get(`/admin/users/list/${list}.json`, (request) => {
        requests.push({ list, ...request.queryParams });
        return helper.response([{ id: 7, username: `${list}_user` }]);
      });
    }
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
  });
}

function usernames() {
  return [
    ...document.querySelectorAll(".users-list .admin-users-list__username"),
  ].map((link) => link.textContent.trim());
}

acceptance("Admin - All users tab, new navigation off", function (needs) {
  const requests = [];
  needs.user({ admin: true });
  usersLists(needs, requests);

  test("today's users list stays at its URL", async function (assert) {
    await visit("/admin/users/list/staff?username=sam");

    assert.strictEqual(currentURL(), "/admin/users/list/staff?username=sam");
    assert.dom(".admin-feature-users").doesNotExist();
    assert.deepEqual(usernames(), ["staff_user"]);
    assert.strictEqual(requests.at(-1).filter, "sam", "the search applies");
  });
});

acceptance("Admin - All users tab, new navigation on", function (needs) {
  const requests = [];
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  usersLists(needs, requests);
  needs.hooks.beforeEach(() => (requests.length = 0));

  test("the tab lists active users in place", async function (assert) {
    await visit(TAB_URL);

    assert.strictEqual(currentURL(), TAB_URL);
    assert.dom(".admin-feature-users").exists();
    assert.dom(".admin-feature-users__list").hasValue("active");
    assert.deepEqual(usernames(), ["active_user"]);
    assert.dom(".admin-users__header-export-users").exists();
  });

  test("another list is the tab's ?list=, unfiltered and unsorted", async function (assert) {
    await visit(`${TAB_URL}?order=created&username=sam`);
    await select(".admin-feature-users__list", "bots");

    assert.strictEqual(currentURL(), `${TAB_URL}?list=bots`);
    assert.deepEqual(usernames(), ["bots_user"]);
    assert.strictEqual(requests.at(-1).list, "bots");
    const { filter, order } = requests.at(-1);
    assert.true([undefined, ""].includes(filter), "no search");
    assert.true([undefined, ""].includes(order), "no sort order");

    await select(".admin-feature-users__list", "active");

    assert.strictEqual(currentURL(), TAB_URL, "active is the default");
  });

  test("the list reads its filters from the tab's query params", async function (assert) {
    await visit(`${TAB_URL}?list=staff&username=sam&order=created&asc=true`);

    assert.deepEqual(usernames(), ["staff_user"]);
    assert.strictEqual(requests.at(-1).list, "staff");
    assert.strictEqual(requests.at(-1).filter, "sam");
    assert.strictEqual(requests.at(-1).order, "created");
    assert.strictEqual(requests.at(-1).asc, "true");
  });

  test("sorting writes the order to the tab's query params", async function (assert) {
    await visit(`${TAB_URL}?list=new`);
    await click(
      ".users-list .directory-table__column-header--username.sortable"
    );

    assert.strictEqual(requests.at(-1).order, "username");
    assert.true(
      currentURL().startsWith(`${TAB_URL}?`),
      "the URL stays on the tab"
    );
    assert.true(currentURL().includes("list=new"), "the list stays");
    assert.true(currentURL().includes("order=username"), "the order is kept");
  });

  test("today's list URLs open the tab with their list and search", async function (assert) {
    await visit("/admin/users/list/active");
    assert.strictEqual(currentURL(), TAB_URL);

    await visit("/admin/users/list/staff?username=sam");
    assert.strictEqual(currentURL(), `${TAB_URL}?list=staff&username=sam`);
    assert.deepEqual(usernames(), ["staff_user"]);
    assert.strictEqual(requests.at(-1).filter, "sam");

    await visit("/admin/users");
    assert.strictEqual(currentURL(), TAB_URL);
  });
});

acceptance(
  "Admin - All users tab, new navigation on, moderator",
  function (needs) {
    const requests = [];
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    usersLists(needs, requests);

    test("today's list URL stays, and the tab lists users in place", async function (assert) {
      await visit("/admin/users/list/staff");

      assert.strictEqual(currentURL(), "/admin/users/list/staff");

      await visit(`${TAB_URL}?list=staff`);

      assert.dom(".admin-feature-users").exists();
      assert.deepEqual(usernames(), ["staff_user"]);
      assert.dom(".admin-users__header-export-users").doesNotExist();
    });
  }
);
