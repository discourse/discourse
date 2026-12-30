import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import topicFixtures from "discourse/tests/fixtures/topic";
import { OK } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const CHECKED_BLOCKQUOTE = `
  <blockquote class="discourse-automation">
    <details>
      <summary>Checked</summary>
      <input type="button" value="Mark as checked" class="btn btn-checked" />
    </details>
  </blockquote>
`;

acceptance("Automation - Append last checked by", function (needs) {
  let checkedPostIds;

  needs.user({ admin: true });

  needs.hooks.beforeEach(() => {
    checkedPostIds = [];
  });

  needs.pretender((server, helper) => {
    server.get("/guidelines.html", () =>
      OK(`<div class="cooked"><p>Guidelines</p>${CHECKED_BLOCKQUOTE}</div>`)
    );

    server.get("/t/280.json", () => {
      const topic = cloneJSON(topicFixtures["/t/280/1.json"]);
      topic.post_stream.posts[0].cooked = `<p>Topic post</p>${CHECKED_BLOCKQUOTE}`;
      return helper.response(topic);
    });

    server.put("/append-last-checked-by/:post_id", (request) => {
      checkedPostIds.push(Number(request.params.post_id));
      return helper.response({ success: "OK" });
    });
  });

  test("renders /guidelines without error when content has a checked button", async function (assert) {
    await visit("/guidelines");

    assert
      .dom(".body-page .btn-checked")
      .exists("renders the checked button on /guidelines");

    await click(".body-page .btn-checked");

    assert.deepEqual(
      checkedPostIds,
      [],
      "does not send a checked request when there is no post model"
    );
  });

  test("wires up the checked button on topic posts", async function (assert) {
    const firstPostId = topicFixtures["/t/280/1.json"].post_stream.posts[0].id;

    await visit("/t/internationalization-localization/280");
    await click("#post_1 .btn-checked");

    assert.deepEqual(
      checkedPostIds,
      [firstPostId],
      "sends a checked request with the post id"
    );
  });
});
