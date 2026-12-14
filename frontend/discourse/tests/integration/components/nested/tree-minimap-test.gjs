import { getOwner } from "@ember/owner";
import { click, render, settled, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import NestedTreeMinimap from "discourse/components/nested/tree-minimap";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Nested | TreeMinimap", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.store = getOwner(this).lookup("service:store");
    this.topic = this.store.createRecord("topic", {
      id: 42,
      slug: "nested-minimap-topic",
      user_id: 1,
      details: { can_create_post: true },
    });

    this.rootNodes = [
      {
        post: this.store.createRecord("post", {
          id: 101,
          post_number: 2,
          username: "alice",
          user_id: 2,
          cooked: "<p>First root thread about minimap geometry.</p>",
          like_count: 14,
          direct_reply_count: 1,
          total_descendant_count: 1,
        }),
        children: [
          {
            post: this.store.createRecord("post", {
              id: 102,
              post_number: 3,
              username: "op_author",
              user_id: 1,
              cooked: "<p>OP reply inside the first thread.</p>",
              like_count: 8,
              direct_reply_count: 0,
              total_descendant_count: 0,
            }),
            children: [],
          },
        ],
      },
      {
        post: this.store.createRecord("post", {
          id: 103,
          post_number: 4,
          username: "bob",
          user_id: 3,
          cooked: "<p>Second top-level thread.</p>",
          like_count: 5,
          direct_reply_count: 0,
          total_descendant_count: 0,
        }),
        children: [],
      },
    ];
  });

  test("renders tree bars, hover preview tooltip, and jumps on root step", async function (assert) {
    const jumpedTo = [];
    this.onJumpToPost = (postNumber) => jumpedTo.push(postNumber);

    await render(
      <template>
        <NestedTreeMinimap
          @hasMoreRoots={{true}}
          @onJumpToPost={{this.onJumpToPost}}
          @pinnedPostIds={{this.pinnedPostIds}}
          @rootNodes={{this.rootNodes}}
          @topic={{this.topic}}
          @totalRootCount={{8}}
        />
      </template>
    );

    assert.dom(".nested-minimap-rail").exists();
    assert.dom(".nested-minimap__bar").exists({ count: 3 });
    assert
      .dom('.nested-minimap__bar[data-minimap-post="3"]')
      .hasClass("--op", "marks OP bar");
    assert
      .dom(".nested-minimap__more-btn")
      .includesText("+6 more threads", "shows remaining unloaded thread count");

    const viewport = document.querySelector(".nested-minimap__viewport");
    const rect = viewport.getBoundingClientRect();
    const restWidth = Number(
      document
        .querySelector('.nested-minimap__bar[data-minimap-post="2"]')
        .getAttribute("width")
    );
    await triggerEvent(viewport, "pointermove", { clientY: rect.top + 10 });

    assert.dom(".nested-minimap-tooltip").exists();
    assert.dom(".nested-minimap-tooltip__author").hasText("@alice");
    assert
      .dom(".nested-minimap-tooltip__excerpt")
      .includesText("First root thread about minimap geometry.");
    assert.true(
      Number(
        document
          .querySelector('.nested-minimap__bar[data-minimap-post="2"]')
          .getAttribute("width")
      ) > restWidth,
      "hovered tick elongates with the magnification wave"
    );

    await click('.nested-minimap__step-btn[title="Next thread"]');
    assert.deepEqual(
      jumpedTo,
      [2],
      "Next thread from OP jumps to the first root post"
    );
  });

  test("rebuilds silhouette when tree-changed event fires after collapsing", async function (assert) {
    this.expansionState = new Map();

    await render(
      <template>
        <NestedTreeMinimap
          @expansionState={{this.expansionState}}
          @rootNodes={{this.rootNodes}}
          @topic={{this.topic}}
          @totalRootCount={{2}}
        />
      </template>
    );

    assert.dom(".nested-minimap__bar").exists({ count: 3 });

    this.expansionState.set(2, { expanded: false, collapsed: true });
    getOwner(this)
      .lookup("service:app-events")
      .trigger("nested-replies:tree-changed");

    await new Promise((r) =>
      requestAnimationFrame(() => requestAnimationFrame(r))
    );
    await settled();

    assert.dom(".nested-minimap__bar").exists({ count: 2 });
    assert
      .dom('.nested-minimap__bar[data-minimap-post="2"]')
      .hasClass("--collapsed");
  });

  test("renders drawer mode with preview card and jump action", async function (assert) {
    const jumpedTo = [];
    let closed = false;
    this.onJumpToPost = (postNumber) => jumpedTo.push(postNumber);
    this.onCloseDrawer = () => (closed = true);

    await render(
      <template>
        <NestedTreeMinimap
          @drawerMode={{true}}
          @drawerOpen={{true}}
          @onCloseDrawer={{this.onCloseDrawer}}
          @onJumpToPost={{this.onJumpToPost}}
          @rootNodes={{this.rootNodes}}
          @topic={{this.topic}}
          @totalRootCount={{2}}
        />
      </template>
    );

    assert.dom(".nested-minimap-drawer").exists();
    assert.dom(".nested-minimap-drawer__preview-card").includesText("@alice");

    await click(".nested-minimap-drawer__preview-card");
    assert.deepEqual(jumpedTo, [2]);
    assert.true(closed);
  });
});
