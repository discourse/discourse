import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import draftsFixtures from "discourse/tests/fixtures/drafts";
import { acceptance } from "../helpers/qunit-helpers.js";

acceptance("User Activity / Drafts - empty state", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    const emptyResponse = { drafts: [], retention_enabled: true };

    server.get("/drafts.json", () => {
      return helper.response(emptyResponse);
    });
  });

  test("It renders the empty state panel", async function (assert) {
    await visit("/u/eviltrout/activity/drafts");
    assert.dom("div.empty-state").exists();
    assert.dom(".post-list__empty-text").doesNotExist();
    assert.dom(".user-drafts-header__link").exists("links to discarded drafts");
  });
});

acceptance("User Activity / Drafts - retention disabled", function (needs) {
  needs.user();
  needs.settings({ discarded_drafts_retention_days: 0 });

  needs.pretender((server, helper) => {
    server.get("/drafts.json", () => helper.response({ drafts: [] }));
  });

  test("does not link to discarded drafts", async function (assert) {
    await visit("/u/eviltrout/activity/drafts");
    assert.dom(".user-drafts-header").doesNotExist();
  });
});

acceptance("User Activity / Drafts - retention unavailable", function (needs) {
  needs.user();
  needs.settings({ discarded_drafts_retention_days: 7 });

  needs.pretender((server, helper) => {
    server.get("/drafts.json", () =>
      helper.response({
        ...structuredClone(draftsFixtures["/drafts.json"]),
        retention_enabled: false,
      })
    );
  });

  test("does not promise recovery when the server cannot retain drafts", async function (assert) {
    await visit("/u/eviltrout/activity/drafts");
    assert.dom(".user-drafts-header").doesNotExist();
    await click(".user-stream-item:first-child .remove-draft");
    assert.dom(".dialog-header").exists();
    assert.dom(".dialog-body").doesNotExist();
  });
});

acceptance("User Activity / Drafts - visiting another user", function (needs) {
  const currentUser = "eviltrout";
  const anotherUser = "charlie";

  needs.user();

  test("redirects to the current user drafts page", async function (assert) {
    await visit(`/u/${anotherUser}/activity/drafts`);

    assert.strictEqual(currentURL(), `/u/${currentUser}/activity/drafts`);
  });
});

acceptance("User Activity / Drafts - not signed in", function () {
  test("redirects to the login page", async function (assert) {
    await visit("/u/eviltrout/activity/drafts");

    assert.strictEqual(currentURL(), "/latest");
  });
});

acceptance("User Activity / Drafts - discarded", function (needs) {
  needs.user();

  let duringRestore;
  let restored = false;
  let deleted = false;

  needs.pretender((server, helper) => {
    server.get("/discarded_drafts.json", () =>
      helper.response({
        discarded_drafts: [
          {
            id: 42,
            draft_key: "new_topic_1",
            sequence: 0,
            draft_username: "eviltrout",
            username: "eviltrout",
            deleted_at: "2026-10-24T10:00:00.000Z",
            created_at: "2026-10-23T10:00:00.000Z",
            data: JSON.stringify({ title: "Lost post", reply: "Long content" }),
          },
        ],
      })
    );

    server.put("/discarded_drafts/42/restore.json", () => {
      duringRestore?.();
      restored = true;
      return helper.response({
        draft: JSON.stringify({
          title: "Lost post",
          reply: "Long content",
          action: "createTopic",
        }),
        draft_sequence: 0,
      });
    });

    server.delete("/discarded_drafts/42.json", () => {
      deleted = true;
      return helper.response(204, {});
    });
  });

  needs.hooks.beforeEach(() => {
    duringRestore = null;
    restored = false;
    deleted = false;
  });

  test("lists discarded drafts and restores one into the composer", async function (assert) {
    await visit("/u/eviltrout/activity/drafts/discarded");

    assert.dom(".user-drafts-header__description").exists();
    assert
      .dom(".user-nav__activity-drafts")
      .hasAttribute("aria-current", "location", "keeps Drafts current");
    assert.dom(".user-nav__activity-drafts a").hasClass("active");
    assert.dom(".user-stream-item").exists({ count: 1 });
    assert.dom(".user-stream-item .resume-draft").doesNotExist();

    await click(".user-stream-item .restore-draft");

    assert.true(restored, "restores the draft on the server");
    assert.dom(".user-stream-item").doesNotExist();
    assert.dom("#reply-control .d-editor-input").hasValue("Long content");
  });

  test("keeps edits made while the restore request is in flight", async function (assert) {
    await visit("/u/eviltrout/activity/drafts/discarded");
    const composer = this.owner.lookup("service:composer");
    await composer.open({
      action: "createTopic",
      draftKey: "new_topic_2",
      draftSequence: 0,
    });
    duringRestore = () => composer.model.set("reply", "Work in progress");

    await click(".restore-draft");

    assert.true(restored);
    assert.dom(".restore-draft").doesNotExist();
    assert.dom("#reply-control .d-editor-input").hasValue("Work in progress");
  });

  test("cancelling a restore keeps the current edits and the discarded draft", async function (assert) {
    await visit("/u/eviltrout/activity/drafts/discarded");
    const composer = this.owner.lookup("service:composer");
    await composer.open({
      action: "createTopic",
      draftKey: "new_topic_2",
      draftSequence: 0,
    });
    composer.model.set("reply", "Work in progress");

    await click(".restore-draft");
    await click(".discard-draft-modal__cancel-btn");

    assert.false(restored, "the restore request was not sent");
    assert.dom(".restore-draft").exists("the discarded draft is still listed");
    assert
      .dom("#reply-control .d-editor-input")
      .hasValue("Work in progress", "the current edits survive");
  });

  test("deletes a discarded draft permanently after confirmation", async function (assert) {
    await visit("/u/eviltrout/activity/drafts/discarded");
    await click(".user-stream-item .remove-draft");
    await click(".dialog-footer .btn-danger");

    assert.true(deleted, "deletes the draft on the server");
    assert.dom(".user-stream-item").doesNotExist();
    assert.dom("div.empty-state").exists();
  });
});
