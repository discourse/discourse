import { click, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import discoveryFixtures from "discourse/tests/fixtures/discovery-fixtures";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

const STORAGE_KEY = "discourse-solved-hide-category-change-confirmation";

acceptance("Solved Bulk Removal Confirmation", function (needs) {
  let bulkRequests;

  needs.user({ admin: true });

  needs.site({
    categories: [
      {
        id: 100,
        name: "Solved",
        slug: "solved",
        permission: 1,
        custom_fields: { enable_accepted_answers: "true" },
      },
      { id: 200, name: "Unsolved", slug: "unsolved", permission: 1 },
      {
        id: 300,
        name: "Also solved",
        slug: "also-solved",
        permission: 1,
        custom_fields: { enable_accepted_answers: "true" },
      },
    ],
  });

  needs.hooks.beforeEach(() => (bulkRequests = 0));
  needs.hooks.afterEach(() => localStorage.removeItem(STORAGE_KEY));

  needs.pretender((server, helper) => {
    server.get("/latest.json", () => {
      const json = cloneJSON(discoveryFixtures["/latest.json"]);
      json.topic_list.topics.forEach((topic, index) => {
        topic.category_id = 100;
        topic.has_accepted_answer = index === 0;
      });
      return helper.response(json);
    });

    server.put("/topics/bulk", () => {
      bulkRequests++;
      return helper.response({ topic_ids: [] });
    });
  });

  async function bulkMoveTwoTopicsTo(categoryId) {
    await visit("/latest");
    await click("button.bulk-select");
    const [first, second] = findAll("input.bulk-select");
    await click(first);
    await click(second);
    await click(".bulk-select-topics-dropdown-trigger");
    await click(".dropdown-menu__item .update-category");

    const categoryChooser = selectKit(
      ".topic-bulk-actions-modal .category-chooser"
    );
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(categoryId);
    await click("#bulk-topics-confirm");
  }

  test("confirms before moving solved topics to a category without solutions", async function (assert) {
    await bulkMoveTwoTopicsTo(200);

    assert
      .dom(".solved-bulk-removal-confirmation-dialog .dialog-body")
      .hasText(i18n("solved.confirm_bulk_solved_removal", { count: 1 }));
    assert.strictEqual(bulkRequests, 0);

    await click(".dialog-footer .btn-primary");

    assert.strictEqual(bulkRequests, 1);
  });

  test("canceling keeps the bulk modal open without moving topics", async function (assert) {
    await bulkMoveTwoTopicsTo(200);
    await click(".dialog-footer .btn-default");

    assert.dom(".topic-bulk-actions-modal").exists();
    assert.strictEqual(bulkRequests, 0);
  });

  test("moves without confirming when solutions stay enabled", async function (assert) {
    await bulkMoveTwoTopicsTo(300);

    assert.dom(".solved-bulk-removal-confirmation-dialog").doesNotExist();
    assert.strictEqual(bulkRequests, 1);
  });

  test("moves without confirming when the user hid the confirmation", async function (assert) {
    localStorage.setItem(STORAGE_KEY, "true");

    await bulkMoveTwoTopicsTo(200);

    assert.dom(".solved-bulk-removal-confirmation-dialog").doesNotExist();
    assert.strictEqual(bulkRequests, 1);
  });
});
