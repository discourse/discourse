import { module, test } from "qunit";
import {
  firstTab,
  opensElsewhere,
} from "discourse/admin/lib/admin-ia-destination";

module("Unit | Lib | admin-ia-destination", function () {
  test("tabs with an embedded page render in place", function (assert) {
    const item = {
      id: "moderation",
      tabs: [
        { id: "elsewhere", route: "adminUsers" },
        { id: "flags", route: "adminConfig.flags.index" },
      ],
    };

    assert.true(opensElsewhere(item, item.tabs[0]));
    assert.false(opensElsewhere(item, item.tabs[1]));
    assert.strictEqual(firstTab(item).id, "elsewhere");
  });
});
