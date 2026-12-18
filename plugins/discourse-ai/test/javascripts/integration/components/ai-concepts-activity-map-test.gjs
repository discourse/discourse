import { click, render, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setPrefix } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { dashboardIdentifier } from "discourse/plugins/discourse-ai/discourse/components/admin-report-concept-activity";
import AiConceptsActivityMap from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-activity-map";

const concept = (id, name, parentId, views) => ({
  id,
  name,
  slug: name.toLowerCase(),
  parent_id: parentId,
  views,
  posts: 4,
  classified: 4,
  positive: 1,
  negative: 2,
  topic_count: 2,
});

const people = (offset, limit) =>
  Array.from({ length: limit }, (_, i) => ({
    id: offset + i + 10,
    username: `user${offset + i}`,
    avatar_template: "/a/{size}.png",
    posts: offset + i === 0 ? 2 : 0,
    reactions: offset + i === 1 ? 3 : 0,
    reads: 5,
  }));

module("Integration | Component | AiConceptsActivityMap", function (hooks) {
  setupRenderingTest(hooks);
  hooks.afterEach(() => setPrefix(""));

  test("draws concepts, ranks leaves and shows details for the selected concept", async function (assert) {
    const PARTICIPANTS = 100;
    let pageRequest;

    // The test runs as a subfolder install (setPrefix below), so ajax requests
    // are prefixed too.
    const handler = (request) => {
      const query = request.queryParams;
      if (query.participants_offset) {
        pageRequest = query;
        return response({
          participants: people(
            Number(query.participants_offset),
            Number(query.participants_limit)
          ),
          participants_count: PARTICIPANTS,
        });
      }
      if (query.concept_id) {
        return response({
          top_topics: {
            views: [{ id: 9, title: "Hub drops Wi-Fi", url: "/t/hub/9" }],
            posts: [],
          },
          participants: people(0, 60),
          participants_count: PARTICIPANTS,
        });
      }
    };
    pretender.get(
      "/admin/plugins/discourse-ai/ai-concepts/activity.json",
      handler
    );
    pretender.get(
      "/forum/admin/plugins/discourse-ai/ai-concepts/activity.json",
      handler
    );

    const data = {
      concepts: [
        concept(1, "Setup", null, 100),
        concept(2, "Wifi", 1, 70),
        concept(3, "Zigbee", null, 40),
      ],
      neighbors: [{ a: 2, b: 3, similarity: 0.4 }],
      group_views: false,
    };
    const filterParams = { start_date: "2026-11-01", end_date: "2026-12-01" };

    setPrefix("/forum");
    await render(
      <template>
        <AiConceptsActivityMap
          @data={{data}}
          @filterParams={{filterParams}}
          @metric="views"
        />
      </template>
    );

    assert.dom(".ai-concepts-activity__node").exists({ count: 3 });

    const viewWidth = () =>
      Number(
        document
          .querySelector(".ai-concepts-activity__svg")
          .getAttribute("viewBox")
          .split(" ")[2]
      );
    const initialWidth = viewWidth();
    await triggerEvent(".ai-concepts-activity__svg", "wheel", { deltaY: -200 });
    assert.strictEqual(
      viewWidth(),
      initialWidth,
      "plain scrolling doesn't zoom"
    );
    await triggerEvent(".ai-concepts-activity__svg", "wheel", {
      deltaY: -200,
      ctrlKey: true,
    });
    assert.true(viewWidth() < initialWidth, "ctrl + scroll zooms in");
    await click(".ai-concepts-activity__controls button:last-child");
    assert
      .dom(".ai-concepts-activity__link")
      .doesNotExist("neighbor links only show for the selected concept");
    assert
      .dom(".ai-concepts-activity__rank-name")
      .exists({ count: 2 }, "only leaf concepts are ranked");

    await click(".ai-concepts-activity__rank-name");

    assert.dom(".ai-concepts-activity__details").includesText("Wifi");
    assert
      .dom(".ai-concepts-activity__details a[href*='/filter']")
      .hasAttribute(
        "href",
        "/forum/filter?q=concept%3Awifi",
        "respects the subfolder"
      );

    const zigbee = ".ai-concepts-activity__node[data-concept-id='3']";
    await triggerEvent(zigbee, "pointerdown", { clientX: 10, clientY: 10 });
    await triggerEvent(zigbee, "pointerup", { clientX: 60, clientY: 40 });
    await click(zigbee);
    assert
      .dom(".ai-concepts-activity__details")
      .includesText("Wifi", "releasing a pan over a donut doesn't select it");

    await triggerEvent(".ai-concepts-activity__svg", "pointerleave");
    assert
      .dom(".ai-concepts-activity__details")
      .exists("leaving the canvas keeps the selection");
    assert.dom(".ai-concepts-activity__topics").includesText("Hub drops Wi-Fi");
    assert
      .dom(".ai-concepts-activity__node.--related")
      .exists("neighbor is highlighted");
    assert.dom(".ai-concepts-activity__link").exists({ count: 1 });

    assert
      .dom(".ai-concepts-activity__details")
      .includesText("Top participants");
    assert
      .dom(".ai-concepts-activity__participant-badge .d-icon-reply")
      .exists({ count: 1 }, "posts take precedence");
    assert
      .dom(".ai-concepts-activity__participant-badge .d-icon-heart")
      .exists({ count: 1 }, "then reactions");
    assert.dom(".ai-concepts-activity__participant-badge .d-icon-eye").exists();

    const avatars = () =>
      document.querySelectorAll(
        ".ai-concepts-activity__participant:not(.--more)"
      ).length;
    const initial = avatars();
    assert.true(initial > 0, "shows avatars");
    assert.true(initial < PARTICIPANTS, "starts with a few rows");
    assert
      .dom(".ai-concepts-activity__more")
      .hasText(`+${PARTICIPANTS - initial}`);

    await click(".ai-concepts-activity__more");

    assert.true(avatars() > initial, "shows more rows");
    assert.true(
      Number(pageRequest?.participants_offset) >= 60,
      "fetches the next page"
    );
  });

  test("builds dashboard identifiers from the set filters", function (assert) {
    assert.strictEqual(
      dashboardIdentifier({ metric: "views", group: 5 }),
      "default",
      "logged in users is the default group"
    );
    assert.strictEqual(
      dashboardIdentifier({
        category: 4,
        include_subcategories: false,
        group: 12,
        metric: "posts",
      }),
      "category=4&group=12&metric=posts"
    );
  });
});
