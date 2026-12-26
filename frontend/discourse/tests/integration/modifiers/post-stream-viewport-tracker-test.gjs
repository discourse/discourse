import { find, render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import PostStreamViewportTracker, {
  disableCloaking,
  enableCloaking,
  preventCloaking,
} from "discourse/modifiers/post-stream-viewport-tracker";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

function postSelector(post, { cloaked }) {
  const selector = `[data-post-number="${post.post_number}"]`;

  return cloaked
    ? `${selector}.post-stream--cloaked`
    : `${selector}:not(.post-stream--cloaked, [style])`;
}

module(
  "Integration | Modifier | post-stream-viewport-tracker",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(async function () {
      enableCloaking();

      const tracker = new PostStreamViewportTracker();
      const posts = [1, 2, 3, 4, 5].map((number) => ({
        id: 100 + number,
        post_number: number,
      }));

      const evaluations = new Map();
      const getCloakingData = (post) => {
        evaluations.set(post, (evaluations.get(post) ?? 0) + 1);
        return tracker.getCloakingData(post);
      };

      // The tracker is not set up, so no intersection observer exists and the
      // tests fully control which posts are inside the cloaking area.
      await render(
        <template>
          <div class="posts">
            {{#each posts key="id" as |post|}}
              {{#let (getCloakingData post) as |cloakingData|}}
                <div
                  class={{if cloakingData.active "post-stream--cloaked"}}
                  data-post-number={{post.post_number}}
                  style={{cloakingData.style}}
                  {{tracker.registerPost post}}
                >
                  {{#unless cloakingData.active}}
                    <div style="height: 50px"></div>
                  {{/unless}}
                </div>
              {{/let}}
            {{/each}}
          </div>
        </template>
      );

      let styleMutations = [];
      const mutations = new MutationObserver((records) =>
        styleMutations.push(...records)
      );
      mutations.observe(this.element.querySelector(".posts"), {
        subtree: true,
        attributeFilter: ["style"],
      });

      this.tracker = tracker;
      this.posts = posts;
      this.evaluations = evaluations;
      this.mutations = mutations;

      this.moveInsideCloakingArea = (post, isIntersecting) => {
        tracker.trackCloakedPosts({
          target: this.element.querySelector(
            `[data-post-number="${post.post_number}"]`
          ),
          isIntersecting,
          intersectionRatio: isIntersecting ? 1 : 0,
          intersectionRect: { height: isIntersecting ? 50 : 0 },
        });
      };

      this.styleMutatedPostNumbers = () => {
        const records = [...styleMutations, ...mutations.takeRecords()];
        styleMutations = [];
        return records.map((record) =>
          Number(record.target.dataset.postNumber)
        );
      };

      // posts 1 and 2 are scrolled out of the cloaking area
      this.moveInsideCloakingArea(posts[0], false);
      this.moveInsideCloakingArea(posts[1], false);
      this.moveInsideCloakingArea(posts[2], true);
      this.moveInsideCloakingArea(posts[3], true);
      this.moveInsideCloakingArea(posts[4], true);

      await waitFor(postSelector(posts[1], { cloaked: true }));
      await settled();

      evaluations.clear();
      this.styleMutatedPostNumbers();
    });

    hooks.afterEach(function () {
      this.mutations.disconnect();
      this.tracker.destroy();
      disableCloaking();
    });

    test("cloaks the posts outside the cloaking area preserving their size", async function (assert) {
      const [post1, post2, post3] = this.posts;

      assert
        .dom(postSelector(post1, { cloaked: true }))
        .hasAttribute("style", /height:[\d.]+px/, "post 1 is cloaked");
      assert
        .dom(postSelector(post2, { cloaked: true }))
        .hasAttribute("style", /height:[\d.]+px/, "post 2 is cloaked");
      assert
        .dom(postSelector(post3, { cloaked: false }))
        .doesNotHaveAttribute("style", "post 3 is not cloaked");
    });

    test("keeps the size of an uncloaked post until the next frame", async function (assert) {
      const post = this.posts[1];
      const element = find(postSelector(post, { cloaked: true }));
      const cloakedHeight = element.style.height;

      // The size is kept for a single frame, which polling could miss. Frames
      // are counted because the timeline's time can repeat across frames.
      let frame = 0;
      let frameRequest;
      const countFrames = () => {
        frame++;
        frameRequest = requestAnimationFrame(countFrames);
      };
      countFrames();

      const renders = [];
      const observer = new MutationObserver(() =>
        renders.push({
          frame,
          hasContents: element.childElementCount > 0,
          height: element.style.height,
        })
      );
      observer.observe(element, { attributes: true, childList: true });

      this.moveInsideCloakingArea(post, true);
      await waitFor(postSelector(post, { cloaked: false }));
      observer.disconnect();
      cancelAnimationFrame(frameRequest);

      assert.deepEqual(
        renders.map(({ hasContents, height }) => ({ hasContents, height })),
        [
          { hasContents: true, height: cloakedHeight },
          { hasContents: true, height: "" },
        ],
        "the contents are back before the size is released"
      );
      assert.true(
        renders.at(-1).frame > renders[0].frame,
        "the size is released in a later frame"
      );
    });

    test("only rerenders the posts whose cloaking state changed", async function (assert) {
      const [post1, post2, post3] = this.posts;

      this.moveInsideCloakingArea(post3, false);
      await waitFor(postSelector(post3, { cloaked: true }));
      await settled();

      assert.deepEqual(
        [...this.evaluations],
        [[post3, 1]],
        "only the newly cloaked post is evaluated"
      );
      assert.deepEqual(
        this.styleMutatedPostNumbers(),
        [3],
        "only the style of the newly cloaked post is written"
      );

      this.evaluations.clear();
      this.moveInsideCloakingArea(post3, true);
      await waitFor(postSelector(post3, { cloaked: false }));
      await settled();

      assert.deepEqual(
        [...this.evaluations],
        [[post3, 2]],
        "only the uncloaked post is evaluated, to restore it and to release its size"
      );
      assert.deepEqual(
        [...new Set(this.styleMutatedPostNumbers())],
        [3],
        "only the style of the uncloaked post is written"
      );
      assert
        .dom(postSelector(post1, { cloaked: true }))
        .exists("post 1 is still cloaked");
      assert
        .dom(postSelector(post2, { cloaked: true }))
        .exists("post 2 is still cloaked");
    });

    test("uncloaks a post when cloaking is prevented for it", async function (assert) {
      const [post1, post2, , , post5] = this.posts;

      preventCloaking(post1.id);
      this.moveInsideCloakingArea(post5, true);
      await waitFor(postSelector(post1, { cloaked: false }));
      await settled();

      assert.deepEqual(
        [...this.evaluations],
        [[post1, 2]],
        "only the post with cloaking prevented is evaluated, to restore it and to release its size"
      );
      assert
        .dom(postSelector(post2, { cloaked: true }))
        .exists("post 2 is still cloaked");
    });

    test("cloaks off-screen posts between uncloaked post numbers when monotonic is false", async function (assert) {
      const tracker = new PostStreamViewportTracker({ monotonic: false });
      const posts = [50, 10, 20, 30, 5].map((number) => ({
        id: 200 + number,
        post_number: number,
      }));

      await render(
        <template>
          <div class="non-monotonic-posts">
            {{#each posts key="id" as |post|}}
              {{#let (tracker.getCloakingData post) as |cloakingData|}}
                <div
                  class={{if cloakingData.active "post-stream--cloaked"}}
                  data-post-number={{post.post_number}}
                  style={{cloakingData.style}}
                  {{tracker.registerPost post}}
                >
                  {{#unless cloakingData.active}}
                    <div style="height: 50px"></div>
                  {{/unless}}
                </div>
              {{/let}}
            {{/each}}
          </div>
        </template>
      );

      const move = (post, isIntersecting) => {
        tracker.trackCloakedPosts({
          target: this.element.querySelector(
            `.non-monotonic-posts [data-post-number="${post.post_number}"]`
          ),
          isIntersecting,
          intersectionRatio: isIntersecting ? 1 : 0,
          intersectionRect: { height: isIntersecting ? 50 : 0 },
        });
      };

      try {
        // Post 50 and Post 5 are visible; posts 10, 20, 30 have post_numbers between
        // 5 and 50 but are off-screen and must still be cloaked.
        move(posts[0], true);
        move(posts[1], false);
        move(posts[2], false);
        move(posts[3], false);
        move(posts[4], true);

        await waitFor(
          `.non-monotonic-posts ${postSelector(posts[2], { cloaked: true })}`
        );
        await settled();

        assert
          .dom(
            `.non-monotonic-posts ${postSelector(posts[0], { cloaked: false })}`
          )
          .exists("visible post 50 stays uncloaked");
        assert
          .dom(
            `.non-monotonic-posts ${postSelector(posts[1], { cloaked: true })}`
          )
          .exists("off-screen post 10 is cloaked despite 5 < 10 < 50");
        assert
          .dom(
            `.non-monotonic-posts ${postSelector(posts[2], { cloaked: true })}`
          )
          .exists("off-screen post 20 is cloaked despite 5 < 20 < 50");
        assert
          .dom(
            `.non-monotonic-posts ${postSelector(posts[3], { cloaked: true })}`
          )
          .exists("off-screen post 30 is cloaked despite 5 < 30 < 50");
        assert
          .dom(
            `.non-monotonic-posts ${postSelector(posts[4], { cloaked: false })}`
          )
          .exists("visible post 5 stays uncloaked");
      } finally {
        tracker.destroy();
      }
    });

    test("precloakPost starts off-screen posts cloaked and uncloaks them on intersection", async function (assert) {
      const tracker = new PostStreamViewportTracker({ monotonic: false });
      const posts = [1, 2].map((number) => ({
        id: 300 + number,
        post_number: number,
      }));

      tracker.precloakPost(posts[1], 420);

      await render(
        <template>
          <div class="precloaked-posts">
            {{#each posts key="id" as |post|}}
              {{#let (tracker.getCloakingData post) as |cloakingData|}}
                <div
                  class={{if cloakingData.active "post-stream--cloaked"}}
                  data-post-number={{post.post_number}}
                  style={{cloakingData.style}}
                  {{tracker.registerPost post}}
                >
                  {{#unless cloakingData.active}}
                    <div class="post-body" style="height: 50px"></div>
                  {{/unless}}
                </div>
              {{/let}}
            {{/each}}
          </div>
        </template>
      );

      try {
        assert
          .dom('.precloaked-posts [data-post-number="1"] .post-body')
          .exists("non-precloaked post mounts its body");
        assert
          .dom('.precloaked-posts [data-post-number="2"].post-stream--cloaked')
          .hasAttribute(
            "style",
            /height:420px/,
            "pre-cloaked post starts cloaked with estimated height"
          );
        assert
          .dom('.precloaked-posts [data-post-number="2"] .post-body')
          .doesNotExist("pre-cloaked post does not mount its body initially");

        tracker.trackCloakedPosts({
          target: this.element.querySelector(
            '.precloaked-posts [data-post-number="2"]'
          ),
          isIntersecting: true,
          intersectionRatio: 1,
          intersectionRect: { height: 50 },
        });

        await waitFor(
          `.precloaked-posts ${postSelector(posts[1], { cloaked: false })}`
        );
        assert
          .dom('.precloaked-posts [data-post-number="2"] .post-body')
          .exists("pre-cloaked post mounts its body once intersecting");
      } finally {
        tracker.destroy();
      }
    });

    test("does not cloak 0-height CSS-hidden posts", async function (assert) {
      const tracker = new PostStreamViewportTracker({ monotonic: false });
      const post = { id: 401, post_number: 1 };

      await render(
        <template>
          <div class="hidden-container" style="display: none">
            {{#let (tracker.getCloakingData post) as |cloakingData|}}
              <div
                class={{if cloakingData.active "post-stream--cloaked"}}
                data-post-number={{post.post_number}}
                style={{cloakingData.style}}
                {{tracker.registerPost post}}
              >
                {{#unless cloakingData.active}}
                  <div class="post-body" style="height: 50px"></div>
                {{/unless}}
              </div>
            {{/let}}
          </div>
        </template>
      );

      try {
        const el = this.element.querySelector(
          '.hidden-container [data-post-number="1"]'
        );
        tracker.trackCloakedPosts({
          target: el,
          isIntersecting: false,
          intersectionRatio: 0,
          intersectionRect: { height: 0 },
        });
        await settled();

        assert
          .dom('.hidden-container [data-post-number="1"]')
          .doesNotHaveClass(
            "post-stream--cloaked",
            "does not cloak a 0-height CSS-hidden post"
          );
        assert
          .dom('.hidden-container [data-post-number="1"] .post-body')
          .exists("keeps body mounted inside CSS-hidden container");
      } finally {
        tracker.destroy();
      }
    });
  }
);
