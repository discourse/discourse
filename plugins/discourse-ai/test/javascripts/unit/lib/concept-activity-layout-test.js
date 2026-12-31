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

function rectsOverlap(a, b) {
  return (
    a.x < b.x + b.w - 0.01 &&
    a.x + a.w > b.x + 0.01 &&
    a.y < b.y + b.h - 0.01 &&
    a.y + a.h > b.y + 0.01
  );
}

module("Unit | Lib | concept-activity-layout", function () {
  test("nests children inside their parent without overlaps and skips idle concepts", function (assert) {
    const { nodes, width, height } = buildActivityLayout(
      [
        concept(1, null, 100),
        concept(2, 1, 60),
        concept(3, 1, 40),
        concept(4, 1, 0),
        concept(5, null, 30),
      ],
      [],
      "views",
      { width: 800, height: 500 }
    );
    const byId = Object.fromEntries(nodes.map((n) => [n.id, n]));

    assert.deepEqual(
      Object.keys(byId).map(Number).sort(),
      [1, 2, 3, 5],
      "skips concepts with zero activity"
    );
    assert.true(byId[1].isGroup, "parent with room renders as a group");

    for (const node of nodes) {
      assert.true(node.x >= 0, `node ${node.id} x starts in bounds`);
      assert.true(node.y >= 0, `node ${node.id} y starts in bounds`);
      assert.true(
        node.x + node.w <= width + 0.01,
        `node ${node.id} x ends in bounds`
      );
      assert.true(
        node.y + node.h <= height + 0.01,
        `node ${node.id} y ends in bounds`
      );
    }

    for (const child of [byId[2], byId[3]]) {
      assert.true(
        child.x >= byId[1].x,
        `child ${child.id} left edge inside parent`
      );
      assert.true(
        child.y >= byId[1].y,
        `child ${child.id} top edge inside parent`
      );
      assert.true(
        child.x + child.w <= byId[1].x + byId[1].w + 0.01,
        `child ${child.id} right edge inside parent`
      );
      assert.true(
        child.y + child.h <= byId[1].y + byId[1].h + 0.01,
        `child ${child.id} bottom edge inside parent`
      );
    }

    assert.false(
      rectsOverlap(byId[2], byId[3]),
      "sibling children do not overlap"
    );
    assert.false(
      rectsOverlap(byId[1], byId[5]),
      "top-level nodes do not overlap"
    );
  });

  test("focuses on a subtree when focusId is provided", function (assert) {
    const { nodes, focusNode } = buildActivityLayout(
      [
        concept(1, null, 100),
        concept(2, 1, 60),
        concept(3, 1, 40),
        concept(5, null, 30),
      ],
      [],
      "views",
      { width: 800, height: 500, focusId: 1 }
    );

    assert.strictEqual(focusNode?.id, 1, "returns the focused parent node");
    assert.deepEqual(
      nodes.map((n) => n.id).sort(),
      [2, 3],
      "lays out only the focused node's descendants"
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
