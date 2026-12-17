import { module, test } from "qunit";
import {
  linkedVideoAnchor,
  linksToVideoAt,
  videoAnchor,
  videoLinkFromParams,
  videoLinkUrl,
} from "discourse/lib/video-link";

module("Unit | Lib | video-link", function () {
  test("reads the time a link asks the first video of a post to start at", function (assert) {
    assert.deepEqual(
      videoLinkFromParams(7, 3, new URLSearchParams("t=83")),
      { topicId: 7, postNumber: 3, video: 1, seconds: 83 },
      "from a query string"
    );
    assert.deepEqual(
      videoLinkFromParams(7, 3, { t: "12.5", u: "sam" }),
      { topicId: 7, postNumber: 3, video: 1, seconds: 12.5 },
      "from a route's query params"
    );
  });

  test("reads which video of a post a link asks for", function (assert) {
    assert.deepEqual(
      videoLinkFromParams(7, 3, new URLSearchParams("t=0&v=2")),
      { topicId: 7, postNumber: 3, video: 2, seconds: 0 }
    );
  });

  test("ignores a link that asks nothing it understands", function (assert) {
    assert.strictEqual(
      videoLinkFromParams(7, 3, undefined),
      null,
      "without query params"
    );
    assert.strictEqual(
      videoLinkFromParams(7, 3, { v: "2" }),
      null,
      "without a time"
    );
    assert.strictEqual(
      videoLinkFromParams(7, 3, { t: "1m23s" }),
      null,
      "with a time that is not a number of seconds"
    );
    assert.strictEqual(
      videoLinkFromParams(7, 3, { t: "83", v: "0" }),
      null,
      "with a position no video has"
    );
  });

  test("matches a link to the place of a video in a post", function (assert) {
    const link = { topicId: 7, postNumber: 3, video: 2, seconds: 83 };

    assert.true(linksToVideoAt({ topicId: 7, postNumber: 3, video: 2 }, link));
    assert.false(
      linksToVideoAt({ topicId: 7, postNumber: 3, video: 1 }, link),
      "another video of the post"
    );
    assert.false(
      linksToVideoAt({ topicId: 7, postNumber: 4, video: 2 }, link),
      "another post"
    );
    assert.false(
      linksToVideoAt({ topicId: 8, postNumber: 3, video: 2 }, link),
      "another topic"
    );
    assert.false(
      linksToVideoAt({ topicId: 7, postNumber: 3, video: 2 }, null),
      "no link"
    );
  });

  test("leads a link to the video it asks for inside the post", function (assert) {
    const link = { topicId: 7, postNumber: 3, video: 2, seconds: 83 };
    const post = { post_number: 3, video_assets: [{ token: "tok" }] };

    assert.strictEqual(
      linkedVideoAnchor(post, link),
      videoAnchor({ postNumber: 3, video: 2 })
    );
    assert.strictEqual(
      linkedVideoAnchor({ ...post, post_number: 4 }, link),
      undefined,
      "another post was reached instead"
    );
    assert.strictEqual(
      linkedVideoAnchor({ post_number: 3 }, link),
      undefined,
      "the post shows no video"
    );
    assert.strictEqual(linkedVideoAnchor(post, null), undefined, "no link");
  });

  test("makes the address of a post lead to a time in one of its videos", function (assert) {
    const origin = window.location.origin;

    assert.strictEqual(
      videoLinkUrl("/t/a-topic/7/3", 83),
      `${origin}/t/a-topic/7/3?t=83`,
      "the first video needs no position"
    );
    assert.strictEqual(
      videoLinkUrl("/t/a-topic/7/3?u=sam", 0, 2),
      `${origin}/t/a-topic/7/3?u=sam&t=0&v=2`,
      "keeps what the address already carries"
    );
  });
});
