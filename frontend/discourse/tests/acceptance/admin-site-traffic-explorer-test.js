import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Site traffic explorer - failures", function (needs) {
  let error;

  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/admin/dashboard/site-traffic-explorer.json", () =>
      helper.response(503, error)
    );
  });

  // parity: dashboard.site-traffic.explorer.failed
  test("a query that takes too long suggests a shorter range", async function (assert) {
    error = { error_type: "traffic_query_timeout" };
    await visit("/admin/dashboard/site-traffic-explorer");
    assert
      .dom(".site-traffic-explorer__chart [role=alert]")
      .hasText(i18n("admin.site_traffic_explorer.errors.timeout"));

    error = {};
    await visit("/admin/dashboard/site-traffic-explorer?range=last_7_days");
    assert
      .dom(".site-traffic-explorer__chart [role=alert]")
      .hasText(i18n("admin.site_traffic_explorer.errors.unexpected"));
  });
});
