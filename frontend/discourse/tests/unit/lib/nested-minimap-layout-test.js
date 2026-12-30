import { module, test } from "qunit";
import {
  buildMinimapLayout,
  extractPostExcerpt,
  findMinimapItemAtY,
} from "discourse/lib/nested-minimap-layout";

function makeNode(overrides = {}, children = []) {
  return {
    post: {
      id: overrides.id ?? overrides.post_number ?? 2,
      post_number: overrides.post_number ?? 2,
      username: overrides.username ?? "alice",
      user_id: overrides.user_id ?? 10,
      cooked: overrides.cooked ?? "<p>Sample comment text</p>",
      like_count: overrides.like_count ?? 0,
      direct_reply_count: overrides.direct_reply_count ?? children.length,
      total_descendant_count:
        overrides.total_descendant_count ?? children.length,
      read: overrides.read ?? true,
      ...overrides,
    },
    children,
  };
}

module("Unit | Lib | nested-minimap-layout", function () {
  test("indents bars by tree depth and flags OP, pinned, and unread posts", function (assert) {
    const deepChild = makeNode({
      id: 103,
      post_number: 4,
      username: "op_user",
      user_id: 1,
      read: false,
    });
    const child = makeNode(
      { id: 102, post_number: 3, username: "bob", user_id: 2 },
      [deepChild]
    );
    const root1 = makeNode(
      {
        id: 101,
        post_number: 2,
        username: "alice",
        user_id: 3,
        total_descendant_count: 2,
      },
      [child]
    );
    const root2 = makeNode({
      id: 104,
      post_number: 5,
      username: "carol",
      user_id: 4,
      read: false,
    });

    const layout = buildMinimapLayout({
      rootNodes: [root1, root2],
      topic: { id: 50, user_id: 1 },
      pinnedPostIds: [101],
      currentUserId: 99,
      trackWidth: 148,
    });

    assert.strictEqual(layout.items.length, 4);
    assert.strictEqual(layout.rootBands.length, 2);
    assert.true(layout.hasOP);
    assert.true(layout.hasPinned);
    assert.true(layout.hasUnread);

    const [bar1, bar2, bar3, bar4] = layout.items;
    assert.true(bar1.isRoot);
    assert.true(bar1.isPinned);
    assert.strictEqual(bar1.depth, 0);
    assert.strictEqual(bar2.depth, 1);
    assert.strictEqual(bar3.depth, 2);
    assert.true(bar3.isOP);
    assert.true(bar4.isRoot);
    assert.true(bar4.isUnread);
    assert.true(bar2.x > bar1.x, "depth 1 starts further right than root");
    assert.true(bar3.x > bar2.x, "depth 2 starts further right than depth 1");
    assert.strictEqual(bar4.x, bar1.x, "second root returns to root column");
    for (const bar of layout.items) {
      assert.strictEqual(
        bar.x + bar.width,
        layout.rightEdge,
        `post ${bar.postNumber} anchors flush to the right edge`
      );
    }
  });

  test("omits children of collapsed posts and tracks hidden reply count", function (assert) {
    const child = makeNode({ id: 202, post_number: 3, username: "bob" });
    const root = makeNode(
      {
        id: 201,
        post_number: 2,
        username: "alice",
        total_descendant_count: 5,
      },
      [child]
    );

    const expansionState = new Map([[2, { expanded: false, collapsed: true }]]);

    const layout = buildMinimapLayout({
      rootNodes: [root],
      topic: { id: 50, user_id: 1 },
      expansionState,
    });

    assert.strictEqual(layout.items.length, 1);
    assert.true(layout.items[0].isCollapsed);
    assert.strictEqual(layout.items[0].hiddenReplies, 5);
  });

  test("prefers dynamically fetched children from fetchedChildrenCache", function (assert) {
    const root = makeNode({
      id: 301,
      post_number: 2,
      direct_reply_count: 2,
      total_descendant_count: 2,
    });
    const fetchedChildrenCache = new Map([
      [
        "50:2",
        {
          childNodes: [
            makeNode({ id: 302, post_number: 3, username: "bob" }),
            makeNode({ id: 303, post_number: 4, username: "carol" }),
          ],
        },
      ],
    ]);

    const layout = buildMinimapLayout({
      rootNodes: [root],
      topic: { id: 50, user_id: 1 },
      fetchedChildrenCache,
    });

    assert.strictEqual(layout.items.length, 3);
    assert.deepEqual(
      layout.items.map((item) => item.postNumber),
      [2, 3, 4]
    );
  });

  test("extractPostExcerpt strips Discourse quote blocks", function (assert) {
    const post = {
      cooked:
        '<aside class="quote"><blockquote>Quoted parent text</blockquote></aside><p>Actual reply insight here.</p>',
    };

    assert.strictEqual(extractPostExcerpt(post), "Actual reply insight here.");
  });

  test("findMinimapItemAtY resolves vertical coordinates via binary search", function (assert) {
    const layout = buildMinimapLayout({
      rootNodes: [
        makeNode({ id: 1, post_number: 2 }),
        makeNode({ id: 2, post_number: 3 }),
        makeNode({ id: 3, post_number: 4 }),
      ],
      topic: { id: 1, user_id: 9 },
    });

    const target = layout.items[1];
    assert.strictEqual(
      findMinimapItemAtY(layout.items, target.y + 1)?.postNumber,
      3
    );
  });
});
