import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import notificationsTracking from "discourse/tests/helpers/notifications-tracking-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Category notification level", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.post("/category/1/notifications", () => helper.response({}));
  });

  test("updates the category's notification level", async function (assert) {
    await visit("/c/bug/1");

    await notificationsTracking().selectLevelId(3);

    assert
      .notificationsTracking()
      .hasSelectedLevelName("watching", "shows the new level");
  });
});
