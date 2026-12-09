import { getOwner } from "@ember/owner";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import TopicProgress from "discourse/components/topic-progress";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | topic-progress", function (hooks) {
  setupRenderingTest(hooks);

  for (const docked of [false, true]) {
    test(`uses ${docked ? "the final post" : "scroll progress"} when ${docked ? "docked" : "undocked"} with mobile navigation disabled`, async function (assert) {
      this.siteSettings.mobile_footer_navigation = false;
      this.docked = docked;
      this.topic = {
        currentPost: 3,
        postStream: { loaded: true, filteredPostsCount: 10 },
      };

      await render(
        <template>
          <TopicProgress @docked={{this.docked}} @topic={{this.topic}} />
        </template>
      );

      this.owner
        .lookup("service:app-events")
        .trigger("topic:current-post-scrolled", {
          postIndex: 3,
          percent: 0.3,
        });
      await settled();

      assert
        .dom("#topic-progress .nums")
        .hasText(
          `${docked ? 10 : 3} / 10`,
          "the counter preserves the existing docked behavior"
        );
      assert
        .dom("#topic-progress")
        .hasAttribute(
          "style",
          `--progress-bg-width: ${docked ? 100 : "30.00"}%;`,
          "the fill preserves the existing docked behavior"
        );
      assert.strictEqual(
        document
          .querySelector("#topic-progress-wrapper")
          .classList.contains("docked"),
        docked,
        "the wrapper reflects the docked state"
      );
    });
  }

  test("applies the scroll event that preceded it", async function (assert) {
    this.siteSettings.mobile_footer_navigation = false;
    const topic = {
      currentPost: 3,
      postStream: { loaded: true, filteredPostsCount: 10 },
    };
    const prevEvent = { postIndex: 4, percent: 0.4 };

    await render(
      <template>
        <TopicProgress @prevEvent={{prevEvent}} @topic={{topic}} />
      </template>
    );

    assert
      .dom("#topic-progress .nums")
      .hasText("4 / 10", "the counter starts at the last scroll position");
  });

  test("follows reading state written with set()", async function (assert) {
    this.siteSettings.mobile_footer_navigation = false;
    const topic = getOwner(this)
      .lookup("service:store")
      .createRecord("topic", { id: 1, highest_post_number: 100 });
    topic.postStream.isMegaTopic = true;
    topic.postStream.loaded = true;

    await render(<template><TopicProgress @topic={{topic}} /></template>);

    assert.dom("#topic-progress").hasClass("hidden", "hidden before a post");
    assert.dom(".progress-back").doesNotExist("no back button before a read");

    topic.set("currentPost", 3);
    topic.set("last_read_post_id", 5500);
    topic.set("last_read_post_number", 80);
    await settled();

    assert.dom("#topic-progress").doesNotHaveClass("hidden", "shows progress");
    assert.dom(".progress-back").exists("shows the back button");
  });

  test("keeps the existing markup without mobile navigation", async function (assert) {
    this.siteSettings.mobile_footer_navigation = false;
    const topic = {
      currentPost: 3,
      postStream: { loaded: true, filteredPostsCount: 10 },
    };

    await render(<template><TopicProgress @topic={{topic}} /></template>);

    assert
      .dom("nav#topic-progress > div.nums")
      .exists("themes styling the progress keep their selectors");
    assert
      .dom("#topic-progress-wrapper")
      .doesNotHaveAttribute("role", "the wrapper is unchanged");
  });

  test("moves the fill as soon as the topic scrolls", async function (assert) {
    this.siteSettings.mobile_footer_navigation = false;
    const topic = {
      currentPost: 3,
      postStream: { loaded: true, filteredPostsCount: 10 },
    };
    const appEvents = this.owner.lookup("service:app-events");

    await render(<template><TopicProgress @topic={{topic}} /></template>);

    assert
      .dom("#topic-progress")
      .hasAttribute(
        "style",
        "--progress-bg-width: 0%;",
        "the fill starts empty"
      );

    appEvents.trigger("topic:current-post-scrolled", {
      postIndex: 3,
      percent: 0.325,
    });

    assert
      .dom("#topic-progress")
      .hasAttribute(
        "style",
        "--progress-bg-width: 32.50%;",
        "the fill does not wait for a render"
      );

    appEvents.trigger("topic:current-post-scrolled", {
      postIndex: 4,
      percent: 0.4,
    });
    await settled();

    assert
      .dom("#topic-progress .nums")
      .hasText("4 / 10", "the counter follows the current post");
    assert
      .dom("#topic-progress")
      .hasAttribute(
        "style",
        "--progress-bg-width: 40.00%;",
        "the fill survives the counter re-rendering"
      );
  });

  module("with mobile navigation", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      forceMobile();
      this.siteSettings.mobile_footer_navigation = true;
    });

    test("shows the back button on mega topics", async function (assert) {
      const topic = getOwner(this)
        .lookup("service:store")
        .createRecord("topic", {
          id: 1,
          highest_post_number: 100,
          last_read_post_id: 5500,
          last_read_post_number: 80,
        });
      topic.postStream.isMegaTopic = true;

      await render(<template><TopicProgress @topic={{topic}} /></template>);

      assert.dom(".progress-back").exists();
      assert
        .dom("#topic-progress-wrapper")
        .hasAttribute(
          "role",
          "navigation",
          "the back button has a navigation landmark"
        );
    });

    test("omits the landmark when the topic has no navigation", async function (assert) {
      const topic = {
        currentPost: 1,
        postStream: { loaded: true, filteredPostsCount: 1 },
      };

      await render(
        <template>
          <TopicProgress @showNavigation={{false}} @topic={{topic}} />
        </template>
      );

      assert
        .dom("#topic-progress")
        .doesNotExist("a topic without replies has no counter");
      assert
        .dom("#topic-progress-wrapper")
        .doesNotHaveAttribute("role", "the empty wrapper is not a landmark");
      assert
        .dom("#topic-progress-wrapper")
        .doesNotHaveAttribute(
          "aria-label",
          "the empty wrapper has no accessible name"
        );
    });

    test("names the progress control and updates it as the reader scrolls", async function (assert) {
      const topic = {
        currentPost: 3,
        postStream: { loaded: true, filteredPostsCount: 10 },
      };
      const appEvents = this.owner.lookup("service:app-events");

      await render(<template><TopicProgress @topic={{topic}} /></template>);

      assert
        .dom("#topic-progress-wrapper[role='navigation']")
        .hasAria(
          "label",
          "Topic progress",
          "the navigation landmark has a name"
        );
      assert
        .dom("button#topic-progress")
        .hasAria(
          "label",
          "Topic progress",
          "the button has a name before the first scroll event"
        );

      appEvents.trigger("topic:current-post-scrolled", {
        postIndex: 3,
        percent: 0.3,
      });
      await settled();

      assert
        .dom("#topic-progress .nums")
        .hasText("3 / 10", "the counter shows the current position");
      assert
        .dom("#topic-progress")
        .hasAria(
          "label",
          "Topic progress, 3 of 10",
          "the button name includes the current position"
        )
        .hasAttribute(
          "style",
          "--progress-bg-width: 30.00%;",
          "the fill matches the current position"
        );

      appEvents.trigger("topic:current-post-scrolled", {
        postIndex: 10,
        percent: 1,
      });
      await settled();

      assert
        .dom("#topic-progress")
        .hasAria(
          "label",
          "Topic progress, 10 of 10",
          "the button name follows the reader to the last post"
        );
    });
  });
});
