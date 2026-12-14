import { tracked } from "@glimmer/tracking";
import { click, find, render, rerender, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DiscourseURL from "discourse/lib/url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";
import DPostAccordion from "discourse/ui-kit/d-post-accordion";

module("Integration | Component | DPostAccordion", function (hooks) {
  setupRenderingTest(hooks);

  const posts = [
    {
      id: 1,
      topic_id: 123,
      post_number: 2,
      username: "user1",
      name: "User One",
      avatar_template: "/images/avatar.png",
      cooked: "<p>First excerpt content</p>",
      url: "/t/test-topic/123/2",
      created_at: "2024-01-01T00:00:00Z",
    },
    {
      id: 2,
      topic_id: 123,
      post_number: 3,
      username: "user2",
      name: "User Two",
      avatar_template: "/images/avatar.png",
      cooked: "<p>Second excerpt content</p>",
      url: "/t/test-topic/123/3",
      created_at: "2024-01-02T00:00:00Z",
    },
  ];

  test("preserves expansion for the same posts and resets it when the ordered IDs change", async function (assert) {
    const currentPosts = tracked(posts);
    const item = ".d-post-accordion-item";
    const first = `${item}[data-post='2']`;
    const second = `${item}[data-post='3']`;

    await render(
      <template><DPostAccordion @posts={{currentPosts.value}} /></template>
    );

    await click(`${first} .d-post-accordion-item__toggle`);
    assert
      .dom(first)
      .doesNotHaveAttribute("data-expanded", "first post is collapsed");

    currentPosts.value = [
      {
        ...posts[0],
        name: "Updated user",
        username: "updated-user",
        cooked: "<p>Updated excerpt</p>",
      },
      { ...posts[1] },
    ];
    await rerender();
    assert
      .dom(first)
      .doesNotHaveAttribute(
        "data-expanded",
        "a new payload does not expand the post"
      );
    assert
      .dom(first)
      .hasAttribute("data-username", "updated-user", "metadata still updates");
    await click(`${first} .d-post-accordion-item__toggle`);
    assert
      .dom(`${first} .d-post-accordion-item__content`)
      .hasText("Updated excerpt", "content still updates");

    currentPosts.value = [...currentPosts.value].reverse();
    await rerender();
    assert
      .dom(second)
      .hasAttribute(
        "data-expanded",
        "",
        "the new first post expands after reordering"
      );
    assert
      .dom(first)
      .doesNotHaveAttribute("data-expanded", "the former first post collapses");

    currentPosts.value = [currentPosts.value[1]];
    await rerender();
    assert
      .dom(first)
      .hasAttribute(
        "data-expanded",
        "",
        "the remaining post expands when the first post is removed"
      );

    await click(`${first} .d-post-accordion-item__toggle`);
    currentPosts.value = [...currentPosts.value, posts[1]];
    await rerender();
    assert
      .dom(first)
      .hasAttribute(
        "data-expanded",
        "",
        "adding a post restores default expansion"
      );
    assert
      .dom(second)
      .doesNotHaveAttribute("data-expanded", "the added post starts collapsed");

    await click(`${first} .d-post-accordion-item__toggle`);
    currentPosts.value = [];
    await rerender();
    assert
      .dom(item)
      .doesNotExist("no posts are rendered when the list is empty");

    currentPosts.value = posts;
    await rerender();
    assert
      .dom(first)
      .hasAttribute(
        "data-expanded",
        "",
        "default expansion also resets after an empty list"
      );
  });

  test("renders posts with default metadata section", async function (assert) {
    await render(<template><DPostAccordion @posts={{posts}} /></template>);

    assert.dom(".d-post-accordion").exists();
    assert.dom(".d-post-accordion-item").exists({ count: 2 });
    assert.dom(".d-post-accordion-item__header").exists({ count: 2 });
    assert.dom(".d-post-accordion-item__body").exists({ count: 2 });
    assert.dom(".d-post-accordion-item__content").exists({ count: 2 });
    assert.dom(".d-post-accordion-item__read-more").exists({ count: 2 });

    assert
      .dom(":nth-child(1 of .d-post-accordion-item) .read-more-link")
      .hasAttribute("href", posts[0].url);
    assert
      .dom(":nth-child(1 of .d-post-accordion-item) .date-link")
      .hasAttribute("href", posts[0].url);
    assert
      .dom(":nth-child(2 of .d-post-accordion-item) .read-more-link")
      .hasAttribute("href", posts[1].url);
    assert
      .dom(":nth-child(2 of .d-post-accordion-item) .date-link")
      .hasAttribute("href", posts[1].url);
  });

  test("date link is announced with an abbreviated date instead of the full date and time", async function (assert) {
    const clock = fakeTime("2026-07-13T12:00:00", null, true);

    try {
      const recentPosts = [
        { ...posts[0], created_at: moment().subtract(2, "days").toISOString() },
      ];

      await render(
        <template><DPostAccordion @posts={{recentPosts}} /></template>
      );

      assert.dom(".date-link").hasAria("label", "2 days ago");
      assert
        .dom(".date-link > span[aria-hidden=true] .relative-date")
        .exists("the relative date and its tooltip are accessibility-hidden");
    } finally {
      clock.restore();
    }
  });

  test("yields custom header", async function (assert) {
    await render(
      <template>
        <DPostAccordion @posts={{posts}}>
          <:header>
            <div class="custom-header">Header content</div>
          </:header>
        </DPostAccordion>
      </template>
    );

    assert.dom(".d-post-accordion__header .custom-header").exists();
    assert
      .dom(".d-post-accordion__header .custom-header")
      .hasText("Header content");
  });

  test("yields custom itemMetadata, replacing the default", async function (assert) {
    await render(
      <template>
        <DPostAccordion @posts={{posts}}>
          <:itemMetadata>
            <div class="custom-metadata">Metadata content</div>
          </:itemMetadata>
        </DPostAccordion>
      </template>
    );

    assert.dom(".d-post-accordion-item__metadata").exists({ count: 2 });
    assert.dom(".d-post-accordion-item__metadata .custom-metadata").exists();
    assert
      .dom(".d-post-accordion-item__metadata .custom-metadata")
      .hasText("Metadata content");
    assert.dom(".d-post-accordion-item__metadata .user-link").doesNotExist();
    assert.dom(".d-post-accordion-item__metadata .date-link").doesNotExist();
  });

  test("yields custom beforeItemContent", async function (assert) {
    await render(
      <template>
        <DPostAccordion @posts={{posts}}>
          <:beforeItemContent>
            <div class="custom-before-content">Before content</div>
          </:beforeItemContent>
        </DPostAccordion>
      </template>
    );

    assert
      .dom(".d-post-accordion-item__content .custom-before-content")
      .exists({ count: 2 });
  });

  test("handles empty posts array", async function (assert) {
    const emptyPosts = [];

    await render(<template><DPostAccordion @posts={{emptyPosts}} /></template>);

    assert.dom(".d-post-accordion").doesNotExist();
  });

  test("renders item without content when cooked is empty", async function (assert) {
    const postsWithoutContent = [
      {
        id: 3,
        topic_id: 123,
        post_number: 4,
        username: "user3",
        name: "User Three",
        avatar_template: "/images/avatar.png",
        cooked: null,
        url: "/t/test-topic/123/4",
        created_at: "2024-01-03T00:00:00Z",
      },
    ];

    await render(
      <template><DPostAccordion @posts={{postsWithoutContent}} /></template>
    );

    assert.dom(".d-post-accordion-item--has-content").doesNotExist();
    assert.dom(".d-post-accordion-item__body").doesNotExist();
    assert.dom(".d-post-accordion-item__jump").exists();
    assert
      .dom(".d-post-accordion-item__jump")
      .hasAttribute("href", postsWithoutContent[0].url);
  });

  test("first post is expanded by default, others are collapsed", async function (assert) {
    await render(<template><DPostAccordion @posts={{posts}} /></template>);

    assert
      .dom(":nth-child(1 of .d-post-accordion-item)")
      .hasAttribute("data-expanded");

    assert
      .dom(":nth-child(2 of .d-post-accordion-item)")
      .doesNotHaveAttribute("data-expanded");
  });

  test("toggle button expands collapsed post and collapses expanded post", async function (assert) {
    await render(<template><DPostAccordion @posts={{posts}} /></template>);

    const firstItem = ":nth-child(1 of .d-post-accordion-item)";
    const secondItem = ":nth-child(2 of .d-post-accordion-item)";

    await click(`${secondItem} .d-post-accordion-item__toggle`);
    assert.dom(secondItem).hasAttribute("data-expanded");
    assert.dom(firstItem).hasAttribute("data-expanded");

    await click(`${firstItem} .d-post-accordion-item__toggle`);
    assert.dom(firstItem).doesNotHaveAttribute("data-expanded");
    assert.dom(secondItem).hasAttribute("data-expanded");
  });

  const fiveLinePost = [
    {
      id: 1,
      topic_id: 123,
      post_number: 2,
      username: "user1",
      name: "User One",
      avatar_template: "/images/avatar.png",
      cooked: "<p>Line 1<br/>Line 2<br/>Line 3<br/>Line 4<br/>Line 5</p>",
      url: "/t/test-topic/123/2",
      created_at: "2024-01-01T00:00:00Z",
    },
  ];

  test("post is truncated if longer than linesDisplayed", async function (assert) {
    await render(
      <template>
        <DPostAccordion @linesDisplayed="2" @posts={{fiveLinePost}} />
      </template>
    );

    assert
      .dom(".d-post-accordion-item")
      .hasAttribute("data-overflowing", "true");
  });

  test("remeasures overflow when a same-ID excerpt grows in a capped box", async function (assert) {
    const shortPost = {
      ...posts[0],
      cooked: '<div style="height: 48px">Short</div>',
    };
    const currentPosts = tracked([shortPost]);
    const item = ".d-post-accordion-item";
    const excerpt = ".d-post-accordion-item__content";

    await render(
      <template>
        {{! This cap makes the content height change without a box resize. }}
        {{! eslint-disable ember/template-no-forbidden-elements }}
        <style>
          .fixed-excerpt .d-post-accordion-item__content {
            box-sizing: border-box;
            padding: 0;
            max-height: 48px;
          }
        </style>
        {{! eslint-enable ember/template-no-forbidden-elements }}
        <DPostAccordion class="fixed-excerpt" @posts={{currentPosts.value}} />
      </template>
    );
    await waitFor(`${item}[data-overflowing='false']`);
    assert.strictEqual(
      find(excerpt).clientHeight,
      48,
      "the short excerpt fits the cap"
    );

    currentPosts.value = [
      { ...shortPost, cooked: '<div style="height: 96px">Long</div>' },
    ];
    await rerender();
    await waitFor(`${item}[data-overflowing='true']`);
    assert.strictEqual(
      find(excerpt).clientHeight,
      48,
      "the capped box did not grow"
    );
    assert
      .dom(item)
      .hasAttribute(
        "data-overflowing",
        "true",
        "the longer excerpt gets a fade"
      );
  });

  test("post is not truncated if shorter than linesDisplayed", async function (assert) {
    await render(
      <template>
        <DPostAccordion @linesDisplayed="10" @posts={{fiveLinePost}} />
      </template>
    );

    await waitFor(".d-post-accordion-item[data-overflowing='false']");

    assert
      .dom(".d-post-accordion-item")
      .hasAttribute("data-overflowing", "false");
  });

  test("@defaultExpanded can expand every post or none", async function (assert) {
    await render(
      <template>
        <div class="all">
          <DPostAccordion @defaultExpanded="all" @posts={{posts}} />
        </div>
        <div class="none">
          <DPostAccordion @defaultExpanded="none" @posts={{posts}} />
        </div>
      </template>
    );

    assert
      .dom(".all .d-post-accordion-item[data-expanded]")
      .exists({ count: 2 }, "all expands every post");
    assert
      .dom(".none .d-post-accordion-item[data-expanded]")
      .doesNotExist("none collapses every post");
  });

  test("clicking the header toggles the post", async function (assert) {
    await render(<template><DPostAccordion @posts={{posts}} /></template>);

    const secondItem = ":nth-child(2 of .d-post-accordion-item)";
    await click(`${secondItem} .d-post-accordion-item__controls`);

    assert.dom(secondItem).hasAttribute("data-expanded");
  });

  test("clicking the header of a post without content opens the post", async function (assert) {
    const routeTo = sinon.stub(DiscourseURL, "routeTo");
    const postsWithoutContent = [{ ...posts[0], cooked: null }];

    await render(
      <template><DPostAccordion @posts={{postsWithoutContent}} /></template>
    );
    await click(".d-post-accordion-item__metadata .dot-separator");

    assert.true(
      routeTo.calledOnceWith(posts[0].url),
      "the header routes to the post"
    );
  });
});
