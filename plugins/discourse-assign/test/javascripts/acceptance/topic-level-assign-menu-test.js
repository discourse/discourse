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

    await click("#topic-footer-dropdown-reassign .btn");
    await click(`li[data-value='unassign-from-post-${post.id}']`);
    await publishToMessageBus("/staff/topic-assignment", {
      type: "unassigned",
      topic_id: topic.id,
      post_id: post.id,
      assigned_type: "User",
    });

    assert
      .dom("#topic-footer-dropdown-reassign-body ul[role='menu']")
      .doesNotExist("The menu is closed");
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
      helper.response({ topic_assignments: assignments, version: "version" })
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

      const stack = "#topic-footer-dropdown-reassign .assignment-avatars";
      assert
        .dom(`${stack} .avatar`)
        .exists(
          { count: total === 3 ? 2 : 3 },
          "shows up to three user avatars"
        );
      assert
        .dom(`${stack} .assignment-avatars__group`)
        .doesNotExist("groups do not appear in the avatar stack");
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

      await click("#topic-footer-dropdown-reassign .btn");
      assert
        .dom("li[data-value^='unassign-assignment-']")
        .exists({ count: total }, "the menu retains every direct assignment");
    });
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

    await click("#topic-footer-dropdown-reassign .btn");
    await click("li[data-value='unassign-assignment-103']");

    assert
      .dom(".assignment-avatars__overflow")
      .doesNotExist("the count updates after removing an assignee");
    assert
      .dom(".assignment-avatars__group")
      .doesNotExist("groups stay out of the avatar stack");
  });
});
