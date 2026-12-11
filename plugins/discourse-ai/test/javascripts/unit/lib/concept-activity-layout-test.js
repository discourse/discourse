import { module, test } from "qunit";
import {
  buildActivityLayout,
  sentimentSegments,
} from "discourse/plugins/discourse-ai/discourse/lib/concept-activity-layout";

const concept = (id, parentId, views, extra = {}) => ({
  id,
  name: `Concept ${id}`,
  parent_id: parentId,
  views,
  posts: 0,
  classified: 0,
  positive: 0,
  negative: 0,
  ...extra,
});

module("Unit | Lib | concept-activity-layout", function () {
  test("nests children inside their parent without overlaps and skips idle concepts", function (assert) {
    const { nodes } = buildActivityLayout(
      [
        concept(1, null, 100),
        concept(2, 1, 60),
        concept(3, 1, 40),
        concept(4, 1, 0),
        concept(5, null, 30),
      ],
      [],
      "views"
    );
    const byId = Object.fromEntries(nodes.map((n) => [n.id, n]));

    assert.deepEqual(Object.keys(byId).map(Number).sort(), [1, 2, 3, 5]);
    for (const child of [byId[2], byId[3]]) {
      const distance = Math.hypot(child.x - byId[1].x, child.y - byId[1].y);
      assert.true(
        distance + child.r <= byId[1].r + 0.01,
        "child inside parent"
      );
    }
    assert.true(
      Math.hypot(byId[2].x - byId[3].x, byId[2].y - byId[3].y) >=
        byId[2].r + byId[3].r,
      "siblings don't overlap"
    );
    assert.true(
      Math.hypot(byId[1].x - byId[5].x, byId[1].y - byId[5].y) >=
        byId[1].r + byId[5].r,
      "top-level concepts don't overlap"
    );
  });

  test("splits posts into sentiment segments, keeping unclassified posts separate", function (assert) {
    const segments = sentimentSegments(
      concept(1, null, 0, {
        posts: 10,
        classified: 8,
        positive: 4,
        negative: 2,
      })
    );

    assert.deepEqual(
      segments.map((s) => [s.key, s.share]),
      [
        ["negative", 0.2],
        ["neutral", 0.2],
        ["positive", 0.4],
        ["unclassified", 0.2],
      ]
    );
  });
});
