import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureOverview from "discourse/admin/components/admin-feature-overview";
import { setPrefix } from "discourse/lib/get-url";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const URL = "/admin/feature-summaries/backups.json";

const HEALTHY = {
  status: { state: "on", label: "Running" },
  facts: [
    { label: "Endpoint", value: "https://example.com/mcp", copy: true },
    { label: "Version", value: "1.2" },
  ],
  numbers: [
    {
      heading: "Usage",
      items: [
        { label: "Backups", value: 3, url: "/admin/backups" },
        { label: "Size", value: 2048, formatted: "2 KB", tooltip: "On disk" },
      ],
    },
  ],
  checklist: [{ label: "Turn it on", complete: true }],
  activity: {
    items: [{ label: "Backup made", at: "2026-12-18T10:00:00Z" }],
    url: "/admin/backups/logs",
  },
  links: [{ label: "Settings", url: "/admin/backups/settings" }],
};

module("Integration | Component | AdminFeatureOverview", function (hooks) {
  setupRenderingTest(hooks);

  test("shows a healthy feature's status, facts, numbers, activity and links", async function (assert) {
    pretender.get(URL, () => response(HEALTHY));

    await render(
      <template><AdminFeatureOverview @feature="backups" /></template>
    );

    assert
      .dom(".admin-feature-overview__status .d-pill")
      .hasClass("--success")
      .hasText("Running");
    assert
      .dom(".admin-feature-overview__fact:first-child code")
      .hasText("https://example.com/mcp");
    assert.dom(".admin-feature-overview__copy").exists({ count: 1 });
    assert
      .dom(".admin-feature-overview__numbers .d-stat-tile")
      .exists({ count: 2 });
    assert
      .dom(".admin-feature-overview__numbers a.d-stat-tile__value")
      .hasAttribute("href", "/admin/backups");
    assert.dom(".admin-feature-overview__numbers").includesText("2 KB");
    assert
      .dom(".admin-feature-overview__numbers .d-stat-tile__tooltip")
      .exists({ count: 1 });
    assert
      .dom(".admin-feature-overview__setup")
      .doesNotExist("nothing left to set up");
    assert.dom(".admin-feature-overview__activity").includesText("Backup made");
    assert
      .dom(".admin-feature-overview__view-all")
      .hasAttribute("href", "/admin/backups/logs");
    assert
      .dom(".admin-feature-overview__links a")
      .hasAttribute("href", "/admin/backups/settings");
  });

  test("prefixes its links on a subfolder install", async function (assert) {
    setPrefix("/forum");
    pretender.get(URL, () => response(HEALTHY));

    await render(
      <template><AdminFeatureOverview @feature="backups" /></template>
    );

    assert
      .dom(".admin-feature-overview__numbers a.d-stat-tile__value")
      .hasAttribute("href", "/forum/admin/backups");
    assert
      .dom(".admin-feature-overview__view-all")
      .hasAttribute("href", "/forum/admin/backups/logs");
    assert
      .dom(".admin-feature-overview__links a")
      .hasAttribute("href", "/forum/admin/backups/settings");
  });

  test("doesn't link to the feature's tabs that aren't there", async function (assert) {
    addAdminFeature({
      section: "spaces",
      item: { id: "rooms", icon: "video" },
      tabs: [{ id: "overview", overview: true }, { id: "settings" }],
    });
    const url = "/admin/features/spaces/rooms";
    pretender.get("/admin/feature-summaries/rooms.json", () =>
      response({
        numbers: [
          {
            heading: "Last 7 days",
            items: [{ label: "Rooms", value: 0, url: `${url}/rooms` }],
          },
        ],
        checklist: [
          { label: "Add a room", complete: false, url: `${url}/rooms` },
          { label: "Turn it on", complete: false, url: `${url}/settings` },
        ],
      })
    );

    await render(
      <template><AdminFeatureOverview @feature="rooms" /></template>
    );

    assert.dom(".d-stat-tile").exists();
    assert.dom(".d-stat-tile a").doesNotExist();
    assert.dom(".admin-feature-overview__step").exists({ count: 2 });
    assert
      .dom(".admin-feature-overview__step a")
      .exists({ count: 1 })
      .hasText("Turn it on")
      .hasAttribute("href", `${url}/settings`);
  });

  test("lists the setup steps while some are left", async function (assert) {
    pretender.get(URL, () =>
      response({
        status: { state: "needs_setup", label: "Needs setup" },
        checklist: [
          { label: "Turn it on", complete: true },
          { label: "Add a client", complete: false, url: "/admin/clients" },
        ],
      })
    );

    await render(
      <template><AdminFeatureOverview @feature="backups" /></template>
    );

    assert.dom(".admin-feature-overview__status .d-pill").hasClass("--warning");
    assert
      .dom(".admin-feature-overview__step.--complete")
      .exists({ count: 1 })
      .hasText("Turn it on");
    assert
      .dom(".admin-feature-overview__step:not(.--complete) a")
      .hasAttribute("href", "/admin/clients");
    assert
      .dom(".admin-feature-overview__step:not(.--complete) .d-icon-far-circle")
      .exists("an open to-do, not a bullet");
  });

  test("leaves out the status and empty parts the summary doesn't have", async function (assert) {
    pretender.get(URL, () =>
      response({
        numbers: [{ heading: "Usage", items: [{ label: "Tools", value: 4 }] }],
      })
    );

    await render(
      <template><AdminFeatureOverview @feature="backups" /></template>
    );

    assert.dom(".admin-feature-overview__status").doesNotExist();
    assert.dom(".admin-feature-overview__facts").doesNotExist();
    assert.dom(".admin-feature-overview__setup").doesNotExist();
    assert.dom(".admin-feature-overview__activity").doesNotExist();
    assert.dom(".admin-feature-overview__links").doesNotExist();
    assert
      .dom(".admin-feature-overview__numbers .d-stat-tile")
      .exists({ count: 1 });
    assert
      .dom(".admin-feature-overview__numbers a.d-stat-tile__value")
      .doesNotExist("a number without a URL isn't a link");
  });

  test("says when it can't load, and tries again", async function (assert) {
    let fail = true;
    pretender.get(URL, () => (fail ? response(500, {}) : response(HEALTHY)));

    await render(
      <template><AdminFeatureOverview @feature="backups" /></template>
    );

    assert.dom(".admin-load-error").exists();

    fail = false;
    await click(".admin-load-error .btn-primary");

    assert.dom(".admin-load-error").doesNotExist();
    assert.dom(".admin-feature-overview__status").exists();
  });

  test("follows the switch in the page's header", async function (assert) {
    const toggles = this.owner.lookup("service:admin-feature-toggles");
    toggles.values = { enable_backups: false };
    let status = { state: "off", label: "Off" };
    pretender.get(URL, () => response({ status }));
    pretender.put("/admin/site_settings/enable_backups", () => {
      status = { state: "on", label: "Daily" };
      return response({});
    });
    await render(
      <template><AdminFeatureOverview @feature="backups" /></template>
    );

    toggles.toggle("enable_backups", "Backups");
    await settled();

    assert.dom(".admin-feature-overview__status").hasText("Daily");
  });
});
