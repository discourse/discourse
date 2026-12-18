import { click, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import topicWithAssignedPosts from "../fixtures/topic-with-assigned-posts.js";

acceptance("Multiple topic assignments", function (needs) {
  needs.user({ can_assign: true });
  needs.settings({
    assign_enabled: true,
    assign_allow_multiple_topic_assignees: true,
  });
  let assignments;
  let removed;
  let saved;
  let canAddMultiple;
  needs.hooks.beforeEach(function () {
    canAddMultiple = true;
    removed = [];
    saved = null;
    assignments = [
      {
        id: 101,
        target_id: 44,
        target_type: "Topic",
        assigned_to_type: "User",
        assigned_to: {
          id: 1,
          username: "martin",
          avatar_template: "/letter_avatar_proxy/v4/letter/m/87869e/{size}.png",
        },
        note: "Review the character references",
      },
      {
        id: 102,
        target_id: 44,
        target_type: "Topic",
        assigned_to_type: "User",
        assigned_to: {
          id: 2,
          username: "sam",
          avatar_template: "/letter_avatar_proxy/v4/letter/s/87869e/{size}.png",
        },
        note: "Check the publication details",
      },
    ];
  });
  needs.pretender((server, helper) => {
    server.get("/assign/suggestions", () =>
      helper.response({ suggestions: [], groups: [] })
    );
    server.get("/t/44.json", () =>
      helper.response({
        ...topicWithAssignedPosts(),
        topic_assignments: assignments,
      })
    );
    server.get("/assign/topics/:topic_id/assignments", () =>
      helper.response({
        topic_assignments: assignments,
        max_assignments: 20,
        active_post_assignments: 2,
        can_add_multiple: canAddMultiple,
      })
    );
    server.put("/assign/topics/:topic_id/assignments", (request) => {
      saved = JSON.parse(request.requestBody);
      assignments = saved.assignments.map((entry) => ({
        ...assignments.find((assignment) => assignment.id === entry.id),
        note: entry.note,
      }));
      return helper.response({
        topic_assignments: assignments,
      });
    });
    server.delete("/assign/assignments/:id", (request) => {
      removed.push(Number(request.params.id));
      assignments = assignments.filter(
        (assignment) => assignment.id !== Number(request.params.id)
      );
      return helper.response(204);
    });
  });

  test("shows each note and removes only the selected direct assignment from the footer", async function (assert) {
    await visit("/t/assignment-topic/44");
    assert
      .dom(".topic-assign-menu-trigger .avatar")
      .exists({ count: 2 }, "the footer stacks the direct assignees");
    await click(".topic-assign-menu-trigger");
    assert
      .dom(
        ".topic-assign-menu__row[data-menu-option-id^='unassign-assignment-'] .topic-assign-menu__name"
      )
      .exists({ count: 2 }, "both direct assignees are listed");
    assert
      .dom(".topic-assign-menu__note")
      .exists({ count: 2 }, "each note is displayed separately");
    assert
      .dom("[data-menu-option-id='unassign-assignment-101'] .btn")
      .hasAria(
        "label",
        "Unassign @martin from topic",
        "removal identifies the assignee and scope"
      );
    await click("[data-menu-option-id='unassign-assignment-101'] .btn");
    assert.deepEqual(
      removed,
      [101],
      "the request removes an assignment rather than clearing the topic"
    );
    await click(".topic-assign-menu-trigger");
    assert
      .dom(
        ".topic-assign-menu__row[data-menu-option-id^='unassign-assignment-'] .topic-assign-menu__name"
      )
      .hasText("sam", "the other assignee remains");
    assert
      .dom(".topic-assign-menu__note")
      .hasText("Check the publication details", "their note remains");
  });

  test("keeps editing and removal available after multiple assignments are disabled", async function (assert) {
    this.owner.lookup(
      "service:site-settings"
    ).assign_allow_multiple_topic_assignees = false;
    canAddMultiple = false;
    await visit("/t/assignment-topic/44");
    await click(".topic-assign-menu-trigger");
    await click("[data-menu-option-id='reassign'] .btn");

    assert
      .dom(".d-modal .alert-info")
      .hasText(
        "Multi-user topic assignments have been disabled, you will only be able to remove assignees from this topic until one remains",
        "explains why multiple assignments can only be reduced"
      );
    assert
      .dom(".topic-assignments-editor__row")
      .exists({ count: 2 }, "both existing assignments are retained");
    assert
      .dom(".d-modal .email-group-user-chooser")
      .doesNotExist("new assignees cannot be added to the collection");
    await formKit()
      .field("assignments.0.note")
      .fillIn("Updated while disabled");
    await click(".d-modal__footer .btn-primary");
    assert.strictEqual(
      saved.assignments.length,
      2,
      "editing a note preserves both assignments"
    );
    assert.strictEqual(
      saved.assignments[0].note,
      "Updated while disabled",
      "notes remain editable"
    );

    await click(".topic-assign-menu-trigger");
    await click("[data-menu-option-id='reassign'] .btn");
    await click(findAll(".topic-assignments-editor__remove")[1]);
    assert
      .dom(".topic-assignments-editor__row")
      .exists({ count: 1 }, "an individual assignee can be removed");
    assert
      .dom(".d-modal .email-group-user-chooser")
      .doesNotExist(
        "another assignee cannot be added alongside the remaining one"
      );
    await click(".d-modal__footer .btn-primary");
    assert.strictEqual(
      saved.assignments.length,
      1,
      "the collection can be reduced to one assignee"
    );

    await click(".topic-assign-menu-trigger");
    await click("[data-menu-option-id='reassign'] .btn");
    assert
      .dom(".topic-assignments-editor")
      .doesNotExist("the topic returns to the single assignment editor");
    assert
      .dom(".d-modal .alert-info")
      .doesNotExist("the notice is no longer needed once one assignee remains");
    assert
      .dom(".d-modal .email-group-user-chooser")
      .exists("the remaining assignment can be replaced normally");
  });

  test("loads the collection modal and saves an edited note atomically", async function (assert) {
    await visit("/t/assignment-topic/44");
    await click(".topic-assign-menu-trigger");
    await click("[data-menu-option-id='reassign'] .btn");
    assert
      .dom(".d-modal .alert-info")
      .doesNotExist(
        "the notice is hidden when multiple assignments are enabled"
      );
    assert
      .dom(".d-modal .topic-assignments-editor__row")
      .exists({ count: 2 }, "the existing modal shows one row per assignment");
    await formKit().field("assignments.0.note").fillIn("Updated reading notes");
    await click(".d-modal__footer .btn-primary");
    assert.strictEqual(
      saved.assignments.length,
      2,
      "one request submits the complete set"
    );
    assert.strictEqual(
      saved.assignments[0].note,
      "Updated reading notes",
      "the note belongs to its assignee"
    );
    assert
      .dom(".d-modal")
      .doesNotExist("the modal closes after the save succeeds");
    await click(".topic-assign-menu-trigger");
    assert
      .dom(".topic-assign-menu__note")
      .includesText(
        "Updated reading notes",
        "the footer reflects the saved assignments"
      );
  });

  [null, "/uploads/default/original/1X/reviewers.png"].forEach((flairUrl) => {
    test(`shows a group ${flairUrl ? "avatar" : "icon"} in the assignment modal`, async function (assert) {
      assignments.push({
        id: 103,
        target_id: 44,
        target_type: "Topic",
        assigned_to_type: "Group",
        assigned_to: {
          id: 42,
          name: "reviewers",
          flair_url: flairUrl,
        },
      });

      await visit("/t/assignment-topic/44");
      await click(".topic-assign-menu-trigger");
      await click("[data-menu-option-id='reassign'] .btn");

      assert
        .dom(".d-modal .topic-assignments-editor__name")
        .includesText("martin", "user assignments remain visible");
      assert
        .dom(".d-modal")
        .includesText("reviewers", "the group uses its name");
      if (flairUrl) {
        assert
          .dom(
            ".d-modal .topic-assignments-editor__group-avatar.avatar-flair-image"
          )
          .exists("the modal shows the group's image");
        assert
          .dom(".d-modal .topic-assignments-editor__group-avatar")
          .hasAttribute("title", "reviewers", "the avatar uses the group name");
      } else {
        assert
          .dom(".d-modal .topic-assignments-editor__group-avatar")
          .doesNotExist("no empty avatar is rendered");
        assert
          .dom(
            ".d-modal .topic-assignments-editor__person > .d-icon-group-plus"
          )
          .exists("the modal falls back to the group icon");
      }
    });
  });
});
