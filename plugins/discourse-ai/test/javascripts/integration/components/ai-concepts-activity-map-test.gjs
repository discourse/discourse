import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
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

module("Integration | Component | AiConceptsActivityMap", function (hooks) {
  setupRenderingTest(hooks);

  test("draws concepts, ranks leaves and shows details for the selected concept", async function (assert) {
    pretender.get(
      "/admin/plugins/discourse-ai/ai-concepts/activity.json",
      (request) => {
        if (request.queryParams.concept_id) {
          return response({
            top_topics: {
              views: [{ id: 9, title: "Hub drops Wi-Fi", url: "/t/hub/9" }],
              posts: [],
            },
            participants_count: 3,
            participants: [
              {
                id: 5,
                username: "ada",
                avatar_template: "/a/{size}.png",
                posts: 2,
                likes: 1,
                reads: 0,
              },
            ],
          });
        }
        return response({
          concepts: [
            concept(1, "Setup", null, 100),
            concept(2, "Wifi", 1, 70),
            concept(3, "Zigbee", null, 40),
          ],
          neighbors: [{ a: 2, b: 3, similarity: 0.4 }],
          group_views: false,
        });
      }
    );

    await render(<template><AiConceptsActivityMap /></template>);

    assert.dom(".ai-concepts-activity__node").exists({ count: 3 });
    assert.dom(".ai-concepts-activity__link").exists({ count: 1 });
    assert
      .dom(".ai-concepts-activity__rank-name")
      .exists({ count: 2 }, "only leaf concepts are ranked");

    await click(".ai-concepts-activity__rank-name");

    assert.dom(".ai-concepts-activity__details").includesText("Wifi");
    assert.dom(".ai-concepts-activity__topics").includesText("Hub drops Wi-Fi");
    assert
      .dom(".ai-concepts-activity__participant")
      .includesText("ada")
      .includesText("2 posts · 1 like");
    assert
      .dom(".ai-concepts-activity__node.--related")
      .exists("neighbor is highlighted");
  });
});
