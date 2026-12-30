import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  setupTabSettings,
  stubAdminFeatureRequests,
} from "discourse/tests/helpers/admin-ia-helpers";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function setupPretender(server, helper) {
  server.post("/srv/pv", () => helper.response({}));
}

function setupTrackingSessionId(needs) {
  let meta;

  needs.hooks.beforeEach(function () {
    meta = document.createElement("meta");
    meta.name = "discourse-track-view-session-id";
    meta.content = "tracking-session-id";
    document.head.appendChild(meta);

    this.owner.lookup("service:human-activity-tracker").scheduleFlush = () =>
      null;
  });

  needs.hooks.afterEach(function () {
    meta.remove();
  });
}

function assertBeacon(assert, { navigation }, message) {
  const beacons = pretender.handledRequests.filter(
    (request) => request.url === "/srv/pv"
  );
  assert.strictEqual(beacons.length, 1, message);
  assert.strictEqual(
    JSON.parse(beacons[0].requestBody).navigation,
    navigation,
    `${message} with the expected navigation flag`
  );

  pretender.handledRequests = [];
}

async function navigateAndAssertBeacons(assert) {
  await visit("/");
  assertBeacon(
    assert,
    { navigation: undefined },
    "sends a beacon for the initial page load"
  );

  await click("#site-logo");
  assertBeacon(
    assert,
    { navigation: true },
    "sends a beacon for reloading latest"
  );

  await visit("/t/-/280");
  assertBeacon(
    assert,
    { navigation: true },
    "sends a beacon for navigating to a topic"
  );
}

acceptance("Page tracking - loading slider", function (needs) {
  needs.user();
  needs.pretender(setupPretender);
  setupTrackingSessionId(needs);

  test("sends one beacon per navigation", async function (assert) {
    await navigateAndAssertBeacons(assert);
  });
});

acceptance("Page tracking - loading spinner", function (needs) {
  needs.user();
  needs.pretender(setupPretender);
  setupTrackingSessionId(needs);
  needs.settings({
    page_loading_indicator: "spinner",
  });

  test("sends one beacon per navigation", async function (assert) {
    await navigateAndAssertBeacons(assert);
  });
});

acceptance("Page tracking - without a session ID", function (needs) {
  needs.user();
  needs.pretender(setupPretender);

  test("does not send beacon requests", async function (assert) {
    await visit("/");

    const beaconRequests = pretender.handledRequests.filter(
      (request) => request.url === "/srv/pv"
    );
    assert.strictEqual(
      beaconRequests.length,
      0,
      "page tracking skips the beacon request"
    );
  });
});

acceptance("Page tracking - admin history", function (needs) {
  needs.user({ admin: true, staff: true });
  setupTabSettings(needs.hooks);
  needs.pretender((server, helper) => {
    setupPretender(server, helper);
    stubAdminFeatureRequests(server, helper);
    server.get("/admin/dashboard.json", () =>
      helper.response({
        sections: [],
        configuration: { sections: [] },
        problems: [],
      })
    );
  });
  setupTrackingSessionId(needs);

  test("sends just the username with the tab key and shows it immediately", async function (assert) {
    await visit("/admin/features/users/all-users/1/eviltrout");
    const beacon = pretender.handledRequests.find(
      ({ url }) => url === "/srv/pv"
    );
    const body = JSON.parse(beacon.requestBody);
    assert.strictEqual(
      body.admin_page,
      "admin.new_navigation.registry.tabs.users.all_users.name",
      "uses the owning tab"
    );
    assert.strictEqual(
      body.admin_page_dynamic_title,
      "eviltrout",
      "sends the username alone"
    );

    await visit("/admin");
    assert
      .dom(".admin-home [data-group='recent']")
      .includesText("Users › eviltrout", "shows the detail before persistence");
  });

  test("records a direct load and an in-app visit on the normal pageview beacon", async function (assert) {
    await visit("/admin/features/appearance");
    await visit("/admin/features/logo/mobile");

    assert.false(
      pretender.handledRequests.some(({ url }) =>
        url.includes("/admin/features/history.json")
      ),
      "recording a visit needs no separate history request"
    );
    await visit("/admin");
    assert
      .dom(".admin-home [data-group='recent']")
      .includesText(
        "Logo › Mobile",
        "Home shows the visit while the server list is empty"
      );
    await visit("/admin/history");

    const beacons = pretender.handledRequests
      .filter(({ url }) => url === "/srv/pv")
      .map(({ requestBody }) => JSON.parse(requestBody));
    assert.false(
      beacons.some((body) => "admin_page_dynamic_title" in body),
      "ordinary pages omit the detail name"
    );
    assert.deepEqual(
      beacons.map((body) => body.admin_page),
      [
        "admin.new_navigation.registry.sections.appearance.name",
        "admin.new_navigation.registry.tabs.logo.mobile.name",
        "admin.new_navigation.home.title",
        undefined,
      ],
      "one beacon per page, excluding History from its own list"
    );
    assert
      .dom(".admin-history__pages")
      .includesText(
        "Logo › Mobile",
        "the visit appears before the server saves it"
      );
  });
});
