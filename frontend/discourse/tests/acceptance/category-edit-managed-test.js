import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import pretender, {
  fixturesByUrl,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const ALLOWED_KEYS = [
  "name",
  "slug",
  "color",
  "text_color",
  "style_type",
  "emoji",
  "icon",
  "topic_template",
  "topic_title_placeholder",
  "all_topics_wiki",
  "allow_unlimited_owner_edits_on_first_post",
  "default_slow_mode_seconds",
  "auto_close_hours",
  "auto_close_based_on_last_post",
  "allow_badges",
  "sort_order",
  "sort_ascending",
  "topic_featured_link_allowed",
  "show_subcategory_list",
  "num_featured_topics",
  "default_view",
  "subcategory_list_style",
  "default_top_period",
  "navigate_to_first_post_after_read",
  "search_priority",
  "read_only_banner",
  "default_list_filter",
  "permissions",
];

function managedCategoryPayload(changes = {}) {
  const payload = cloneJSON(fixturesByUrl["/c/1/show.json"]);
  payload.category.can_edit = false;
  payload.category.can_manage_private_space = true;
  Object.assign(payload.category, changes);
  return payload;
}

function stubCategory(server, changes) {
  server.get("/c/1/show.json", () => response(managedCategoryPayload(changes)));
  server.get("/c/bug/find_by_slug.json", () =>
    response(managedCategoryPayload(changes))
  );
  server.get("/categories/find", () =>
    response({ categories: [managedCategoryPayload(changes).category] })
  );
}

function savePayload() {
  const request = pretender.handledRequests.findLast(
    ({ method, requestBody }) => method === "PUT" && requestBody
  );
  return JSON.parse(request.requestBody);
}

acceptance("Category Edit | scoped manager", function (needs) {
  needs.user({ admin: false, moderator: false });
  needs.settings({ email_in: true, tagging_enabled: true });
  needs.pretender((server) => {
    stubCategory(server);
  });

  test("shows only the tabs and controls a scoped manager may use", async function (assert) {
    await visit("/c/bug/edit/general");

    assert.strictEqual(currentURL(), "/c/bug/edit/general");
    assert.dom(".edit-category-general").exists();
    assert.dom(".edit-category-security").exists();
    assert.dom(".edit-category-settings").exists();
    assert.dom(".edit-category-topic-template").exists();

    [
      ".edit-category-moderation",
      ".edit-category-images",
      ".edit-category-tags",
      ".edit-category-localizations",
      ".category-show-advanced-tabs-toggle",
      ".category-type-selector",
      ".edit-category__delete",
      ".category-chooser",
      ".category-visibility",
    ].forEach((selector) =>
      assert.dom(selector).doesNotExist(`${selector} is hidden`)
    );
  });

  test("hides staff-only controls on the settings tab", async function (assert) {
    await visit("/c/bug/edit/settings");

    assert.dom("input[name='email_in']").doesNotExist();
    assert.dom("input[name='position']").doesNotExist();
    assert.dom(".edit-category__delete").doesNotExist();
  });

  test("falls back to the general tab for a staff-only tab", async function (assert) {
    await visit("/c/bug/edit/moderation");

    assert.dom(".edit-category-tab-general").exists();
    assert.dom(".edit-category-tab-moderation").doesNotExist();
  });

  test("saves only allowlisted settings, without untouched permissions", async function (assert) {
    await visit("/c/bug/edit/general");
    await fillIn("input.category-name", "Renamed");
    await click(".d-floating-control-bar .btn-primary");

    const payload = savePayload();
    assert.strictEqual(payload.name, "Renamed");
    assert.deepEqual(
      Object.keys(payload).filter((key) => !ALLOWED_KEYS.includes(key)),
      [],
      "nothing outside the allowlist is sent"
    );
    assert.false("permissions" in payload, "untouched permissions are omitted");
    [
      "acl",
      "category_types",
      "parent_category_id",
      "position",
      "custom_fields",
      "email_in",
      "moderating_group_ids",
      "category_setting_attributes",
    ].forEach((key) => assert.false(key in payload, `${key} is not sent`));
  });
});

acceptance("Category Edit | no edit rights", function (needs) {
  needs.user({ admin: false, moderator: false });
  needs.pretender((server) => {
    stubCategory(server, { can_manage_private_space: false });
  });

  test("redirects to a not found page", async function (assert) {
    await visit("/c/bug/edit/general");

    assert.dom(".edit-category-page").doesNotExist();
  });
});
