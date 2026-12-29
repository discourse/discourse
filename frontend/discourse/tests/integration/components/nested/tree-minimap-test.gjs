import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import {
  click,
  render,
  rerender,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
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

  test("renders compact sort selector and reply action on the desktop rail", async function (assert) {
    const selectedSorts = [];
    let replyClicks = 0;
    this.sort = "top";
    this.onChangeSort = (sort) => selectedSorts.push(sort);
    this.replyAction = () => replyClicks++;

    await render(
      <template>
        <NestedTreeMinimap
          @onChangeSort={{this.onChangeSort}}
          @replyAction={{this.replyAction}}
          @rootNodes={{this.rootNodes}}
          @sort={{this.sort}}
          @topic={{this.topic}}
          @totalRootCount={{2}}
        />
      </template>
    );

    assert
      .dom(".nested-minimap-rail__sort .nested-sort-selector.--compact")
      .exists();
    assert
      .dom(".nested-minimap-rail .nested-sort-selector__label")
      .doesNotExist("compact sort omits the verbose prefix label");
    assert
      .dom(".nested-minimap-rail .nested-sort-selector__trigger")
      .hasText("Top")
      .hasAttribute("title", "Sort replies: Top");

    await click(".nested-minimap-rail .nested-sort-selector__trigger");
    await click(".dropdown-menu .btn:nth-of-type(1)");
    assert.deepEqual(selectedSorts, ["top"]);

    assert
      .dom(".nested-minimap-rail__footer-controls .nested-view__floating-reply")
      .exists();
    await click(
      ".nested-minimap-rail__footer-controls .nested-view__floating-reply"
    );
    assert.strictEqual(replyClicks, 1);
  });
  test("arrow keys move the selection when the page cannot scroll", async function (assert) {
    const jumpedTo = [];
    this.onJumpToPost = (postNumber) => jumpedTo.push(postNumber);

    await render(
      <template>
        <NestedTreeMinimap
          @onJumpToPost={{this.onJumpToPost}}
          @rootNodes={{this.rootNodes}}
          @topic={{this.topic}}
          @totalRootCount={{2}}
        />
      </template>
    );

    const slider = ".nested-minimap__viewport";
    await triggerKeyEvent(slider, "keydown", "ArrowDown");
    await triggerKeyEvent(slider, "keydown", "ArrowDown");
    await triggerKeyEvent(slider, "keydown", "ArrowDown");

    assert.deepEqual(jumpedTo, [2, 3, 4]);
    assert.dom(slider).hasAttribute("aria-valuetext", "Thread 2 of 2, bob");

    await triggerKeyEvent(slider, "keydown", "ArrowUp");
    assert.deepEqual(jumpedTo, [2, 3, 4, 3]);
    assert
      .dom(slider)
      .hasAttribute("aria-valuetext", "Thread 1 of 2, op_author, depth 1");
  });

  test("next thread follows the selected post after roots are prepended", async function (assert) {
    const jumpedTo = [];
    const onJumpToPost = (postNumber) => jumpedTo.push(postNumber);
    const rootNodes = tracked(this.rootNodes);
    const totalRootCount = tracked(2);

    await render(
      <template>
        <NestedTreeMinimap
          @onJumpToPost={{onJumpToPost}}
          @rootNodes={{rootNodes.value}}
          @topic={{this.topic}}
          @totalRootCount={{totalRootCount.value}}
        />
      </template>
    );

    await triggerKeyEvent(".nested-minimap__viewport", "keydown", "ArrowDown");
    assert.deepEqual(jumpedTo, [2]);

    const newRoot = {
      post: this.store.createRecord("post", {
        id: 104,
        post_number: 5,
        username: "carol",
        user_id: 4,
        cooked: "<p>A brand new root.</p>",
      }),
      children: [],
    };
    rootNodes.value = [newRoot, ...rootNodes.value];
    totalRootCount.value = 3;
    await rerender();

    await click('.nested-minimap__step-btn[title="Next thread"]');
    assert.deepEqual(
      jumpedTo,
      [2, 4],
      "steps from the selected root's new position, not its stale index"
    );
  });

  test("updates bar hover and active states in place without recreating SVG rects", async function (assert) {
    this.onJumpToPost = () => {};

    await render(
      <template>
        <NestedTreeMinimap
          @onJumpToPost={{this.onJumpToPost}}
          @rootNodes={{this.rootNodes}}
          @topic={{this.topic}}
          @totalRootCount={{2}}
        />
      </template>
    );

    const bar2 = document.querySelector(
      '.nested-minimap__bar[data-minimap-post="2"]'
    );
    const bar3 = document.querySelector(
      '.nested-minimap__bar[data-minimap-post="3"]'
    );
    const restWidth2 = Number(bar2.getAttribute("width"));

    assert
      .dom(".nested-minimap__endpoint")
      .hasText("OP")
      .hasClass("--at-endpoint");
    assert
      .dom('.nested-minimap__step-btn[title="Previous thread"]')
      .isDisabled();
    assert
      .dom('.nested-minimap__step-btn[title="Next thread"]')
      .isNotDisabled();

    const viewport = document.querySelector(".nested-minimap__viewport");
    assert.dom(viewport).hasAttribute("aria-valuenow", "0");
    const opValueText = viewport.getAttribute("aria-valuetext");
    assert.true(Boolean(opValueText), "sets aria-valuetext on render");

    const rect = viewport.getBoundingClientRect();
    await triggerEvent(viewport, "pointermove", { clientY: rect.top + 10 });

    assert.strictEqual(
      document.querySelector('.nested-minimap__bar[data-minimap-post="2"]'),
      bar2,
      "hovering does not recreate SVG rect elements"
    );
    assert.dom(bar2).hasClass("--hovered");
    assert.dom(bar3).hasClass("--wave");
    assert.true(Number(bar2.getAttribute("width")) > restWidth2);

    await triggerEvent(viewport, "pointerleave");
    assert.dom(bar2).doesNotHaveClass("--hovered");
    assert.dom(bar3).doesNotHaveClass("--wave");
    assert.strictEqual(
      Number(bar2.getAttribute("width")),
      restWidth2,
      "pointerleave restores rest bar width"
    );

    await triggerKeyEvent(viewport, "keydown", "ArrowDown");
    assert.strictEqual(
      document.querySelector('.nested-minimap__bar[data-minimap-post="2"]'),
      bar2,
      "changing active post does not recreate SVG rect elements"
    );
    assert.dom(bar2).hasClass("--active");
    assert
      .dom(".nested-minimap__endpoint")
      .hasText("1 / 2")
      .doesNotHaveClass("--at-endpoint");
    assert
      .dom('.nested-minimap__step-btn[title="Previous thread"]')
      .isNotDisabled();
    assert.notStrictEqual(
      viewport.getAttribute("aria-valuetext"),
      opValueText,
      "updates aria-valuetext when the active post moves"
    );
  });
});
