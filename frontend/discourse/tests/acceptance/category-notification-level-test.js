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

acceptance(
  "Category notification level when muted by parent",
  function (needs) {
    needs.user({ indirectly_muted_category_ids: [1] });
    needs.pretender((server, helper) => {
      server.post("/category/1/notifications", () =>
        helper.response({ indirectly_muted_category_ids: [] })
      );
    });

    test("shows the new level once the inherited mute is cleared", async function (assert) {
      await visit("/c/bug/1");
      assert.notificationsTracking().hasSelectedLevelName("muted");

      await notificationsTracking().selectLevelId(3);

      assert.notificationsTracking().hasSelectedLevelName("watching");
    });
  }
);
