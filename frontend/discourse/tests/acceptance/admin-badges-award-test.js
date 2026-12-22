import { click, triggerEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance, createFile } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Badges - Mass Award", function (needs) {
  needs.user();

  // parity: badges.award.grant-existing
  test("when the badge can be granted multiple times", async function (assert) {
    await visit("/admin/badges/award/new");
    await click(
      '.admin-badge-list-item span[data-badge-name="Both image and icon"]'
    );
    assert
      .dom("label.grant-existing-holders")
      .hasText(
        i18n("admin.badges.mass_award.grant_existing_holders"),
        "checkbox for granting existing holders is displayed"
      );
  });

  // parity: badges.award.grant-existing
  test("when the badge can not be granted multiple times", async function (assert) {
    await visit("/admin/badges/award/new");
    await click('.admin-badge-list-item span[data-badge-name="Only icon"]');
    assert
      .dom(".grant-existing-holders")
      .doesNotExist("checkbox for granting existing holders is not displayed");
  });

  async function award() {
    await visit("/admin/badges/award/new");
    await click('.admin-badge-list-item span[data-badge-name="Only icon"]');
    await triggerEvent("#massAwardCSVUpload", "change", {
      files: [createFile("users.csv", "text/csv")],
    });
    await click(".current-badge .btn-primary");
  }

  // parity: badges.award.bulk-unmatched.list
  test("lists the people a file names who don't exist", async function (assert) {
    pretender.post("/admin/badges/award/:id", () =>
      response({
        matched_users_count: 2,
        unmatched_entries: ["nobody", "noone@example.com"],
        unmatched_entries_count: 2,
      })
    );

    await award();

    assert
      .dom(".current-badge")
      .includesText(i18n("admin.badges.mass_award.success", { count: 2 }))
      .includesText(i18n("admin.badges.mass_award.csv_has_unmatched_users"));
    assert.dom(".current-badge ul").hasText("nobody noone@example.com");
  });

  // parity: badges.award.bulk-errors.message
  test("says why a file can't be used", async function (assert) {
    pretender.post("/admin/badges/award/:id", () =>
      response(422, { errors: ["Not a CSV file"] })
    );

    await award();

    assert.dom(".current-badge").includesText("Not a CSV file");
    assert.dom(".bulk-award-status-icon.failure").exists();
  });
});
