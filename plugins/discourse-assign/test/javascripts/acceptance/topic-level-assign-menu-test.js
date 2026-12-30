import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  publishToMessageBus,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import topicWithAssignedPosts from "../fixtures/topic-with-assigned-posts.js";

const topic = topicWithAssignedPosts();
const post = topic.post_stream.posts[1];

acceptance("Topic level assign menu", function (needs) {
  needs.user();
  needs.settings({
    assign_enabled: true,
  });

  needs.pretender((server, helper) => {
    server.get("/t/44.json", () => helper.response(topic));
    server.put("/assign/unassign", () => {
      return helper.response({ success: true });
    });
  });

  needs.hooks.beforeEach(() => {
    updateCurrentUser({ can_assign: true });
  });

  test("Unassign button unassigns the post", async function (assert) {
    await visit("/t/assignment-topic/44");

    await click(".topic-assign-menu-trigger");
    await click(`[data-menu-option-id='unassign-from-post-${post.id}'] .btn`);
    await publishToMessageBus("/staff/topic-assignment", {
      type: "unassigned",
      topic_id: topic.id,
      post_id: post.id,
      assigned_type: "User",
    });

    assert.dom(".topic-assign-menu-content").doesNotExist("The menu is closed");
    assert
      .dom(".post-stream article#post_2 .assigned-to")
      .doesNotExist("The post is unassigned");
  });
});

acceptance("Topic level assign menu | Avatar overflow", function (needs) {
  needs.user({ can_assign: true });
  needs.settings({
    assign_enabled: true,
    assign_allow_multiple_topic_assignees: true,
  });

  let assignments;
  let topicWithAssignments;

  needs.hooks.beforeEach(() => {
    assignments = [
      {
        id: 101,
        assigned_to_type: "User",
        assigned_to: {
          id: 1,
          username: "martin",
          avatar_template: "/letter_avatar_proxy/v4/letter/m/87869e/{size}.png",
        },
      },
      {
        id: 102,
        assigned_to_type: "Group",
        assigned_to: { id: 42, name: "reviewers" },
      },
      {
        id: 103,
        assigned_to_type: "User",
        assigned_to: {
          id: 2,
          username: "sam",
          avatar_template: "/letter_avatar_proxy/v4/letter/s/87869e/{size}.png",
        },
      },
    ];
    topicWithAssignments = topicWithAssignedPosts();
    const replies = topicWithAssignments.post_stream.posts.slice(1, 3);
    topicWithAssignments.indirectly_assigned_to = Object.fromEntries(
      replies.map((reply, index) => [
        reply.id,
        {
          assigned_to: assignments[index].assigned_to,
          post_number: reply.post_number,
        },
      ])
    );
  });

  needs.pretender((server, helper) => {
    server.get("/t/44.json", () =>
      helper.response({
        ...topicWithAssignments,
        topic_assignments: assignments,
      })
    );
    server.get("/assign/topics/:topic_id/assignments", () =>
      helper.response({ topic_assignments: assignments })
    );
    server.delete("/assign/assignments/:id", (request) => {
      assignments = assignments.filter(
        (assignment) => assignment.id !== Number(request.params.id)
      );
      return helper.response(204);
    });
  });

  [3, 4, 15].forEach((total) => {
    test(`shows an accurate overflow for ${total} unique topic and post assignees`, async function (assert) {
      for (let index = 3; index < total; index++) {
        assignments.push({
          id: 101 + index,
          assigned_to_type: "User",
          assigned_to: {
            id: index,
            username: `reviewer${index}`,
            avatar_template:
              "/letter_avatar_proxy/v4/letter/r/87869e/{size}.png",
          },
        });
      }

      await visit("/t/assignment-topic/44");

      const stack = ".topic-assign-menu-trigger .assignment-avatars";
      assert
        .dom(`${stack} .avatar`)
        .exists(
          { count: 2 },
          "users share the first three slots with the group"
        );
      assert
        .dom(`${stack} .assignment-avatars__group`)
        .exists("the group has a slot in the avatar stack");
      if (total === 3) {
        assert
          .dom(`${stack} .assignment-avatars__overflow`)
          .doesNotExist(
            "duplicate topic and post assignments do not cause overflow"
          );
      } else {
        assert
          .dom(`${stack} .assignment-avatars__overflow`)
          .hasText(`+${total - 3}`, "counts all hidden unique assignees");
      }

      await click(".topic-assign-menu-trigger");
      assert
        .dom(
          "[data-menu-option-id='unassign-assignment-102'] .topic-assign-menu__name"
        )
        .hasText("reviewers", "group rows use the name");
      assert
        .dom(
          "[data-menu-option-id='unassign-assignment-102'] .d-icon-group-plus"
        )
        .exists("the menu keeps the icon when no group avatar exists");
      assert
        .dom("[data-menu-option-id^='unassign-assignment-']")
        .exists({ count: total }, "the menu retains every direct assignment");
    });
  });

  test("shows group avatars in the trigger and topic and post menu rows", async function (assert) {
    Object.assign(assignments[1].assigned_to, {
      flair_url: "/uploads/default/original/1X/reviewers.png",
      flair_bg_color: "ffffff",
      flair_color: "000000",
    });

    await visit("/t/assignment-topic/44");

    assert
      .dom(".assignment-avatars__group.avatar-flair-image")
      .exists("the trigger displays the group image");
    await click(".topic-assign-menu-trigger");
    assert
      .dom(
        "[data-menu-option-id='unassign-assignment-102'] .topic-assign-menu__group-avatar"
      )
      .exists("the topic assignment displays the group avatar");
    assert
      .dom(
        "[data-menu-option-id='unassign-assignment-102'] .topic-assign-menu__name"
      )
      .hasText("reviewers", "the topic row uses the name");
    assert
      .dom(
        "[data-menu-option-id^='unassign-from-post-'] .topic-assign-menu__group-avatar"
      )
      .exists("the post assignment displays the group avatar");
    assert
      .dom(
        "[data-menu-option-id^='unassign-from-post-'] .topic-assign-menu__group-avatar"
      )
      .hasAttribute("title", "reviewers", "the post avatar uses the name");
  });

  test("uses the group name and icon when no avatar is available", async function (assert) {
    await visit("/t/assignment-topic/44");
    assert
      .dom(".assignment-avatars__group .d-icon-group-plus")
      .exists("the trigger falls back to the group icon");
    await click(".topic-assign-menu-trigger");
    assert
      .dom(
        "[data-menu-option-id='unassign-assignment-102'] .topic-assign-menu__name"
      )
      .hasText("reviewers", "the group name is displayed");
  });

  test("shows the group avatar and name for a single topic assignment", async function (assert) {
    this.owner.lookup(
      "service:site-settings"
    ).assign_allow_multiple_topic_assignees = false;
    assignments = [assignments[1]];
    assignments[0].assigned_to.flair_url =
      "/uploads/default/original/1X/reviewers.png";
    topicWithAssignments.assigned_to_group = assignments[0].assigned_to;
    topicWithAssignments.indirectly_assigned_to = {};

    await visit("/t/assignment-topic/44");

    assert
      .dom(".assignment-avatars__group.avatar-flair-image")
      .exists("the single assigned group has an avatar in the trigger");
    await click(".topic-assign-menu-trigger");
    assert
      .dom("[data-menu-option-id='unassign'] .topic-assign-menu__group-avatar")
      .exists("the single assignment row displays the avatar");
    assert
      .dom("[data-menu-option-id='unassign'] .topic-assign-menu__name")
      .hasText("reviewers", "the single assignment row uses the name");
  });

  test("includes assignees found only on posts in the overflow", async function (assert) {
    const reply = topicWithAssignments.post_stream.posts[2];
    topicWithAssignments.indirectly_assigned_to[reply.id].assigned_to = {
      id: 3,
      username: "hunter",
      avatar_template: "/letter_avatar_proxy/v4/letter/h/87869e/{size}.png",
    };

    await visit("/t/assignment-topic/44");

    assert
      .dom(".assignment-avatars__overflow")
      .hasText(
        "+1",
        "the post-only assignee counts alongside the three direct assignees"
      );
    assert
      .dom(".assignment-avatars__overflow")
      .hasAttribute(
        "aria-label",
        "1 more assignee",
        "the overflow has an accessible description"
      );
  });

  test("removes the overflow badge when an assignee is removed", async function (assert) {
    assignments.push({
      id: 104,
      assigned_to_type: "User",
      assigned_to: {
        id: 3,
        username: "hunter",
        avatar_template: "/letter_avatar_proxy/v4/letter/h/87869e/{size}.png",
      },
    });
    await visit("/t/assignment-topic/44");
    assert
      .dom(".assignment-avatars__overflow")
      .hasText("+1", "four unique assignees overflow by one");

    await click(".topic-assign-menu-trigger");
    await click("[data-menu-option-id='unassign-assignment-103'] .btn");

    assert
      .dom(".assignment-avatars__overflow")
      .doesNotExist("the count updates after removing an assignee");
    assert
      .dom(".assignment-avatars__group")
      .exists("the group stays in the avatar stack");
  });
});
