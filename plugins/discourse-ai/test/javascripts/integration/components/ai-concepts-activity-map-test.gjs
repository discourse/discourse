import {
  click,
  fillIn,
  findAll,
  render,
  triggerEvent,
} from "@ember/test-helpers";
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

function buildSampleData() {
  return {
    concepts: [
      concept(1, "Setup", null, 100),
      concept(2, "Wifi", 1, 70),
      concept(3, "Zigbee", null, 40),
    ],
    neighbors: [{ a: 2, b: 3, similarity: 0.42 }],
    group_views: false,
  };
}

module("Integration | Component | AiConceptsActivityMap", function (hooks) {
  setupRenderingTest(hooks);
  hooks.afterEach(() => setPrefix(""));

  // parity: plugin-ai.concepts.activity.details
  test("renders treemap nodes, ranks leaves, and shows details for the selected concept", async function (assert) {
    const PARTICIPANTS = 100;
    // Smaller than MORE_PARTICIPANT_ROWS * default columns (60) so expanding
    // once always fetches a follow-up page regardless of ResizeObserver timing.
    const INITIAL_PAGE = 25;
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
            views: [
              { id: 9, title: "Hub drops Wi-Fi", url: "/t/hub/9", views: 42 },
            ],
            posts: [],
          },
          participants: people(0, INITIAL_PAGE),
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

    const data = buildSampleData();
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

    assert
      .dom(".ai-concepts-activity__node")
      .exists({ count: 3 }, "renders parent group and child/top-level tiles");
    assert
      .dom(".ai-concepts-activity__group[data-concept-id='1']")
      .exists("renders Setup as a group container");
    assert
      .dom(".ai-concepts-activity__link")
      .doesNotExist("neighbor links only show for the selected concept");
    assert
      .dom(".ai-concepts-activity__rank-item")
      .exists({ count: 2 }, "only leaf concepts are ranked");

    await click(".ai-concepts-activity__rank-item");

    assert
      .dom(".ai-concepts-activity__details")
      .includesText("Wifi", "shows selected concept details in sidebar");
    assert
      .dom(".ai-concepts-activity__details a[href*='/filter']")
      .hasAttribute(
        "href",
        "/forum/filter?q=concept%3Awifi",
        "respects the subfolder"
      );
    assert
      .dom(".ai-concepts-activity__topics")
      .includesText("Hub drops Wi-Fi", "shows top topic title");
    assert
      .dom(".ai-concepts-activity__topic-metric")
      .hasText("42", "shows formatted top topic metric");
    assert
      .dom(".ai-concepts-activity__node.--related")
      .exists("highlights neighbor concept on the treemap");
    assert
      .dom(".ai-concepts-activity__link")
      .exists({ count: 1 }, "draws neighbor link overlay when selected");
    assert
      .dom(".ai-concepts-activity__details")
      .includesText("42%", "shows neighbor similarity percentage");

    assert
      .dom(".ai-concepts-activity__details")
      .includesText("Top participants", "shows participants section");
    assert
      .dom(".ai-concepts-activity__participant-badge .d-icon-reply")
      .exists({ count: 1 }, "posts take precedence");
    assert
      .dom(".ai-concepts-activity__participant-badge .d-icon-heart")
      .exists({ count: 1 }, "then reactions");
    assert
      .dom(".ai-concepts-activity__participant-badge .d-icon-eye")
      .exists("then reads");

    const countAvatars = () =>
      findAll(".ai-concepts-activity__participant:not(.--more)").length;
    const initial = countAvatars();
    assert.true(initial > 0, "shows avatars");
    assert.true(initial < PARTICIPANTS, "starts with a few rows");
    assert
      .dom(".ai-concepts-activity__more")
      .hasText(
        `+${PARTICIPANTS - initial}`,
        "shows remaining participant count"
      );

    await click(".ai-concepts-activity__more");

    assert.true(countAvatars() > initial, "shows more rows");
    assert.true(
      Number(pageRequest?.participants_offset) >= INITIAL_PAGE,
      "fetches the next page"
    );

    await click(".ai-concepts-activity__back-btn");
    assert
      .dom(".ai-concepts-activity__ranking")
      .exists("returns to top concepts list");
  });

  // parity: plugin-ai.concepts.activity.zoom
  test("zooms into a group and navigates back with breadcrumbs", async function (assert) {
    const data = buildSampleData();

    await render(
      <template>
        <AiConceptsActivityMap @data={{data}} @metric="views" />
      </template>
    );

    assert
      .dom(".ai-concepts-activity__breadcrumbs")
      .doesNotExist("breadcrumbs are hidden at root");

    await click(".ai-concepts-activity__zoom-btn");

    assert
      .dom(".ai-concepts-activity__breadcrumbs")
      .includesText("Setup", "shows zoomed group in breadcrumbs");
    assert
      .dom(".ai-concepts-activity__node")
      .exists({ count: 1 }, "renders only children of the focused group");
    assert
      .dom(".ai-concepts-activity__node[data-concept-id='2']")
      .exists("renders child concept Wifi");

    await click(".ai-concepts-activity__breadcrumb-link");

    assert
      .dom(".ai-concepts-activity__breadcrumbs")
      .doesNotExist("returns to root view");
    assert
      .dom(".ai-concepts-activity__node")
      .exists({ count: 3 }, "restores all concepts");
  });

  // parity: plugin-ai.concepts.activity.filter
  test("filters concepts and shows hover tooltip", async function (assert) {
    const data = buildSampleData();

    await render(
      <template>
        <AiConceptsActivityMap @data={{data}} @metric="views" />
      </template>
    );

    await fillIn(".ai-concepts-activity__filter input", "zig");

    assert
      .dom(".ai-concepts-activity__rank-item")
      .exists({ count: 1 }, "filters ranking list");
    assert
      .dom(".ai-concepts-activity__node[data-concept-id='2']")
      .hasClass("--dimmed", "dims non-matching treemap tiles");
    assert
      .dom(".ai-concepts-activity__node[data-concept-id='3']")
      .doesNotHaveClass("--dimmed", "keeps matching tile visible");

    await triggerEvent(
      ".ai-concepts-activity__node[data-concept-id='3']",
      "pointerenter",
      { clientX: 80, clientY: 80, pointerType: "mouse" }
    );

    assert
      .dom(".ai-concepts-activity__tooltip")
      .includesText("Zigbee", "shows tooltip on pointer enter");
    assert
      .dom(".ai-concepts-activity__tooltip")
      .includesText("40", "shows metric in tooltip");

    await triggerEvent(
      ".ai-concepts-activity__node[data-concept-id='3']",
      "pointerleave"
    );

    assert
      .dom(".ai-concepts-activity__tooltip")
      .doesNotExist("hides tooltip on pointer leave");
  });

  test("keeps all ancestors un-dimmed when selecting a depth-2 leaf and zooms on group header dblclick", async function (assert) {
    pretender.get("/admin/plugins/discourse-ai/ai-concepts/activity.json", () =>
      response({
        top_topics: { views: [], posts: [] },
        participants: [],
        participants_count: 0,
      })
    );

    const data = {
      concepts: [
        concept(1, "Platform", null, 200),
        concept(2, "Setup", 1, 150),
        concept(3, "Wifi", 2, 100),
        concept(4, "Zigbee", null, 40),
      ],
      neighbors: [],
      group_views: false,
    };

    await render(
      <template>
        <AiConceptsActivityMap @data={{data}} @metric="views" />
      </template>
    );

    await click(".ai-concepts-activity__node[data-concept-id='3']");

    assert
      .dom(".ai-concepts-activity__node[data-concept-id='2']")
      .doesNotHaveClass("--dimmed", "keeps immediate parent un-dimmed");
    assert
      .dom(".ai-concepts-activity__node[data-concept-id='1']")
      .doesNotHaveClass("--dimmed", "keeps grandparent group un-dimmed");
    assert
      .dom(".ai-concepts-activity__node[data-concept-id='4']")
      .hasClass("--dimmed", "dims unrelated node");

    await triggerEvent(
      ".ai-concepts-activity__group[data-concept-id='1'] .ai-concepts-activity__group-title",
      "dblclick"
    );

    assert
      .dom(".ai-concepts-activity__breadcrumbs")
      .includesText("Platform", "double-clicking group header zooms in");
  });

  test("disables double-click zoom and hides tooltip hints in compact mode", async function (assert) {
    const data = buildSampleData();

    await render(
      <template>
        <AiConceptsActivityMap
          @compact={{true}}
          @data={{data}}
          @metric="views"
        />
      </template>
    );

    await triggerEvent(
      ".ai-concepts-activity__group[data-concept-id='1'] .ai-concepts-activity__group-title",
      "dblclick"
    );

    assert
      .dom(".ai-concepts-activity__node")
      .exists({ count: 3 }, "does not zoom in compact mode");

    await triggerEvent(
      ".ai-concepts-activity__node[data-concept-id='3']",
      "pointerenter",
      { clientX: 80, clientY: 80, pointerType: "mouse" }
    );

    assert
      .dom(".ai-concepts-activity__tooltip")
      .exists("still shows hover tooltip in compact mode");
    assert
      .dom(".ai-concepts-activity__tooltip-hint")
      .doesNotExist("hides inspect/zoom hint in compact mode");
  });

  test("pluralizes tooltip metrics", async function (assert) {
    const data = {
      concepts: [{ ...concept(1, "Solo", null, 1), posts: 1, topic_count: 1 }],
      neighbors: [],
      group_views: false,
    };

    await render(
      <template>
        <AiConceptsActivityMap @data={{data}} @metric="views" />
      </template>
    );

    await triggerEvent(
      ".ai-concepts-activity__node[data-concept-id='1']",
      "pointerenter",
      { clientX: 80, clientY: 80, pointerType: "mouse" }
    );

    assert
      .dom(".ai-concepts-activity__tooltip-metrics")
      .includesText("1 logged-in view", "pluralizes singular views");
    assert
      .dom(".ai-concepts-activity__tooltip-metrics")
      .includesText("1 post", "pluralizes singular posts");
    assert
      .dom(".ai-concepts-activity__tooltip-metrics")
      .includesText("1 topic", "pluralizes singular topics");
  });

  // parity: plugin-ai.concepts.activity.dashboard-filters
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
