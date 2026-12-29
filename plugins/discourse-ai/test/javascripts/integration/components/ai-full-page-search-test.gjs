import { tracked } from "@glimmer/tracking";
import { render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import { SEARCH_TYPE_DEFAULT } from "discourse/controllers/full-page-search";
import { cloneJSON } from "discourse/lib/object";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  fixturesByUrl,
} from "discourse/tests/helpers/create-pretender";
import AiFullPageSearch from "discourse/plugins/discourse-ai/discourse/components/ai-full-page-search";

module("Integration | Component | ai-full-page-search", function (hooks) {
  setupRenderingTest(hooks);

  test("a replaced semantic search cannot overwrite the newer results", async function (assert) {
    const requests = [];
    pretender.get(
      "/discourse-ai/embeddings/semantic-search",
      (request) => {
        requests.push(request);
        const body = cloneJSON(fixturesByUrl["/search.json"]);
        if (request.queryParams.q === "first query") {
          // the stale response carries one more post than the newer one
          body.posts.push({ ...body.posts[0], id: body.posts[0].id + 1000 });
        }
        return [200, { "Content-Type": "application/json" }, body];
      },
      true
    );

    const searchTerm = tracked("");
    const appEvents = this.owner.lookup("service:app-events");
    const noop = () => {};

    await render(
      <template>
        <AiFullPageSearch
          @addSearchResults={{noop}}
          @model={{null}}
          @searchTerm={{searchTerm.value}}
          @searchType={{SEARCH_TYPE_DEFAULT}}
          @sortOrder={{0}}
        />
      </template>
    );

    searchTerm.value = "first query";
    appEvents.trigger("full-page-search:trigger-search");
    searchTerm.value = "second query";
    appEvents.trigger("full-page-search:trigger-search");
    await waitUntil(() => requests.length === 2);

    pretender.resolve(requests[1]);
    await waitUntil(() =>
      document.querySelector(".semantic-search__results .badge-notification")
    );
    const newerCount = document
      .querySelector(".semantic-search__results .badge-notification")
      .textContent.trim();

    pretender.resolve(requests[0]);
    await settled();

    assert
      .dom(".semantic-search__results .badge-notification")
      .hasText(newerCount, "the newer search's results are kept");
  });
});
