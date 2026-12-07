import {
  fillIn,
  getRootElement,
  render,
  settled,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import BoardsAddTopicAsCard from "discourse/plugins/boards/discourse/components/modal/boards-add-topic-as-card";

module("Integration | Component | BoardsAddTopicAsCard", function (hooks) {
  setupRenderingTest(hooks);

  test("keeps the latest title results when an older search finishes last", async function (assert) {
    const older = Promise.withResolvers();
    const newer = Promise.withResolvers();
    const olderStarted = Promise.withResolvers();
    const newerStarted = Promise.withResolvers();
    pretender.get("/search/query", async ({ queryParams }) => {
      if (queryParams.term === "road") {
        olderStarted.resolve();
        await older.promise;
        return response({
          topics: [{ id: 1, title: "Road trip", slug: "road-trip" }],
        });
      }
      newerStarted.resolve();
      await newer.promise;
      return response({
        topics: [{ id: 2, title: "Roadmap", slug: "roadmap" }],
      });
    });

    this.owner.lookup("service:modal").containerElement = getRootElement();
    await render(<template><BoardsAddTopicAsCard /></template>);
    const input = ".topic-search-input";
    const rows = ".internal-link-results .search-link";

    const firstInput = fillIn(input, "road");
    await olderStarted.promise;
    const secondInput = fillIn(input, "roadmap");
    await newerStarted.promise;

    newer.resolve();
    await waitFor(`${rows}[data-topic-id='2']`);
    assert.dom(rows).hasText("Roadmap", "matches the latest title input");

    older.resolve();
    await Promise.all([firstInput, secondInput]);
    await settled();
    assert.dom(rows).hasText("Roadmap", "ignores the late older response");
  });
});
