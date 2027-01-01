import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TAB = "/admin/features/spaces/discussion/tags";

const COLORS = {
  id: 42,
  name: "Colors",
  tags: [{ id: 1, name: "red", slug: "red" }],
  parent_tag: [],
  one_per_topic: false,
  permissions: { 0: 1 },
};

function tagGroups(needs) {
  needs.pretender((server, helper) => {
    server.get("/tag_groups", () => helper.response({ tag_groups: [COLORS] }));
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - Tag groups feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ tagging_enabled: true });
  tagGroups(needs);

  test("today's tag groups page stays", async function (assert) {
    await visit("/tag_groups");

    assert.strictEqual(currentURL(), "/tag_groups");
    assert.dom(".tag-groups-sidebar").includesText("Colors");
    assert.dom(".admin-feature-tab").doesNotExist();
  });
});

acceptance("Admin - Tag groups feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true, tagging_enabled: true });
  tagGroups(needs);

  test("the Tags tab edits tag groups in place", async function (assert) {
    await visit(TAB);

    assert.strictEqual(currentURL(), TAB);
    assert.dom(".admin-feature-tab__page").doesNotExist();
    assert
      .dom(
        ".admin-feature-tab[data-tab-id='tags'] .admin-feature-tag-groups__group"
      )
      .hasText("Colors");

    await click(".admin-feature-tag-groups__group");

    assert.strictEqual(currentURL(), TAB);
    assert
      .dom(".admin-feature-tab .tag-group-content h3")
      .hasText(i18n("tagging.groups.edit_title"));
    assert.dom(".tag-group-content .group-name").exists();

    assert.dom(".admin-feature-tag-groups__new").hasText("Add tag group");
    await click(".admin-feature-tag-groups__new");

    assert
      .dom(".admin-feature-tab .tag-group-content h3")
      .hasText(i18n("tagging.groups.new_title"));
  });
});
