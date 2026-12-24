import { click, currentURL, fillIn, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

const TAB_URL = "/admin/features/members/users/all-users";
const MORE = ".d-page-actions__more";
const LISTS = ["active", "new", "staff", "bots", "member"];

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
        adminFeatures: { redirects: [] },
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

acceptance("Admin - All users tab, new select controls", function (needs) {
  needs.user({ admin: true });
  needs.settings({
    admin_new_navigation: true,
    enable_new_select_controls: true,
  });
  usersLists(needs, []);

  test("picks another list", async function (assert) {
    await visit(TAB_URL);
    assert.dSelect(".admin-feature-users__list").hasValue("active");

    await dSelect(".admin-feature-users__list").select("staff");

    assert.strictEqual(currentURL(), `${TAB_URL}?list=staff`);
    assert.deepEqual(usernames(), ["staff_user"]);
  });
});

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
    assert.dom(".admin-feature-users__list").isFocused();
    assert.dom(".admin-users__subheader-new-bot").exists();

    await click(".d-filter-controls__reset");

    assert.strictEqual(currentURL(), TAB_URL, "a reset opens the default");
    assert.dom(".admin-feature-users__list").hasValue("active");
    assert.dom(".admin-users__subheader-new-bot").doesNotExist();
  });

  test("the list reads its filters from the tab's query params", async function (assert) {
    await visit(`${TAB_URL}?list=staff&username=sam&order=created&asc=true`);

    assert.deepEqual(usernames(), ["staff_user"]);
    assert.strictEqual(requests.at(-1).list, "staff");
    assert.strictEqual(requests.at(-1).filter, "sam");
    assert.strictEqual(requests.at(-1).order, "created");
    assert.strictEqual(requests.at(-1).asc, "true");
  });

  test("a list only linked to, like a trust level's, is offered while open", async function (assert) {
    await visit("/admin/users/list/member");

    assert.strictEqual(currentURL(), `${TAB_URL}?list=member`);
    assert.deepEqual(usernames(), ["member_user"]);
    assert.dom(".admin-feature-users__list").hasValue("member");

    await select(".admin-feature-users__list", "staff");

    assert.strictEqual(currentURL(), `${TAB_URL}?list=staff`);
    assert
      .dom(".admin-feature-users__list option[value='member']")
      .doesNotExist("it isn't offered once another list is open");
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

  test("sorting keeps the typed search", async function (assert) {
    await visit(TAB_URL);
    await fillIn(".d-filter-controls__input", "sam,bob");
    await click(
      ".users-list .directory-table__column-header--username.sortable"
    );

    assert.strictEqual(requests.at(-1).filter, "sam,bob");
    assert.dom(".d-filter-controls__input").hasValue("sam,bob");
    assert.true(currentURL().includes("filter=sam"), "in the URL");
    assert.true(currentURL().includes("order=username"), "next to the order");

    await select(".admin-feature-users__list", "staff");
    assert.strictEqual(
      currentURL(),
      `${TAB_URL}?list=staff`,
      "another list starts unfiltered"
    );
    assert.dom(".d-filter-controls__input").hasNoValue();
  });

  test("shown emails stay shown on another list and after leaving the tab", async function (assert) {
    await visit(TAB_URL);
    await click(MORE);
    await click(".admin-users__subheader-show-emails");
    await select(".admin-feature-users__list", "staff");

    assert.strictEqual(requests.at(-1).list, "staff");
    assert.strictEqual(requests.at(-1).show_emails, "true");

    await visit("/latest");
    await visit(TAB_URL);

    await click(MORE);
    assert.dom(".admin-users__subheader-hide-emails").exists();
  });

  test("resetting the filters clears a search from an old link", async function (assert) {
    await visit("/admin/users/list/active?username=sam&order=username");
    await click(".d-filter-controls__reset");

    assert.strictEqual(currentURL(), `${TAB_URL}?order=username`);
    assert.dom(".d-filter-controls__input").hasNoValue();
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

const USER_URL = `${TAB_URL}/1/eviltrout`;

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

function userPages(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/users/list/active.json", () =>
      helper.response([{ id: 1, username: "eviltrout" }])
    );
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
  });
}

acceptance("Admin - User page, new navigation off", function (needs) {
  needs.user({ admin: true });
  userPages(needs);

  test("today's user page stays, and the page under the tab is not found", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert.strictEqual(currentURL(), "/admin/users/1/eviltrout");
    assert.dom(".display-row.username .value").hasText("eviltrout");
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await visit(USER_URL);

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-user__details").doesNotExist();
  });

  test("today's TL3 requirements page links to today's user page", async function (assert) {
    await visit("/admin/users/1/eviltrout/tl3_requirements");

    assert.strictEqual(
      currentURL(),
      "/admin/users/1/eviltrout/tl3_requirements"
    );
    assert
      .dom(".admin-controls .nav-pills li:nth-child(1) a")
      .hasAttribute("href", "/admin/users/1/eviltrout");
  });

  test("today's badges page stays, and links to today's user page", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert
      .dom("a[href$='/badges']")
      .hasAttribute("href", "/admin/users/1/eviltrout/badges");

    await click("a[href$='/badges']");

    assert.strictEqual(currentURL(), "/admin/users/1/eviltrout/badges");
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    assert
      .dom(".admin-controls .nav-pills a")
      .hasAttribute("href", "/admin/users/1/eviltrout");

    await visit(`${USER_URL}/badges`);

    assert.dom(".page-not-found").exists();
    assert.dom("#user-badges").doesNotExist();
  });

  test("the users list links to today's user page", async function (assert) {
    await visit("/admin/users/list/active");
    await click(".users-list .admin-users-list__username");

    assert.strictEqual(currentURL(), "/admin/users/1/eviltrout");
  });
});

acceptance("Admin - User page, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  userPages(needs);

  test("a user in the tab's list opens their page under the tab", async function (assert) {
    await visit(TAB_URL);

    assert
      .dom(".users-list .admin-users-list__username")
      .hasAttribute("href", USER_URL, "the link names the page");

    await click(".users-list .admin-users-list__username");

    assert.strictEqual(currentURL(), USER_URL);
    assert.dom(".admin-user-page .admin-user__details").exists();
    assert.dom(".display-row.username .value").hasText("eviltrout");
    assert.deepEqual(
      crumbs(),
      ["Admin", "Members", "Users", "All users"],
      "the feature's trail leads to the tab"
    );
    assert
      .dom(".d-breadcrumbs")
      .exists({ count: 1 }, "a single breadcrumb trail");
  });

  test("TL3 requirements open under the tab, and back is the user's page", async function (assert) {
    await visit("/admin/users/1/eviltrout/tl3_requirements");

    assert.strictEqual(currentURL(), `${USER_URL}/tl3_requirements`);
    assert.dom(".admin-user-tl3-requirements .tl3-requirements").exists();
    assert.deepEqual(crumbs(), ["Admin", "Members", "Users", "All users"]);
    assert
      .dom(".admin-controls .nav-pills li:nth-child(1) a")
      .hasAttribute("href", USER_URL, "back is the user's page under the tab");

    await click(".admin-controls .nav-pills li:nth-child(1) a");

    assert.strictEqual(currentURL(), USER_URL);
  });

  test("today's user and badges URLs open the pages under the tab", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert.strictEqual(currentURL(), USER_URL);
    assert.dom(".admin-user-page .admin-user__details").exists();

    await visit("/admin/users/1/eviltrout/badges");

    assert.strictEqual(currentURL(), `${USER_URL}/badges`);
  });

  test("the user's badges open under the tab, and back is the user's page", async function (assert) {
    await visit(USER_URL);

    assert
      .dom("a[href$='/badges']")
      .hasAttribute("href", `${USER_URL}/badges`, "the link names the page");

    await click("a[href$='/badges']");

    assert.strictEqual(currentURL(), `${USER_URL}/badges`);
    assert.dom(".admin-user-badges #user-badges").exists();
    assert.dom(`span[data-badge-name="Badge 8"]`).exists();
    assert.deepEqual(crumbs(), ["Admin", "Members", "Users", "All users"]);
    assert
      .dom(".admin-controls .nav-pills a")
      .hasAttribute("href", USER_URL, "back is the user's page under the tab");

    await click(".admin-controls .nav-pills a");

    assert.strictEqual(currentURL(), USER_URL);
  });
});

acceptance("Admin - User page, new navigation on, moderator", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ admin_new_navigation: true });
  userPages(needs);

  test("today's URL stays, and the page under the tab opens", async function (assert) {
    await visit("/admin/users/1/eviltrout");

    assert.strictEqual(currentURL(), "/admin/users/1/eviltrout");

    await visit(USER_URL);

    assert.strictEqual(currentURL(), USER_URL);
    assert.dom(".admin-user-page .admin-user__details").exists();
  });
});
