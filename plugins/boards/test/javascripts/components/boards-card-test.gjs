import { getOwner } from "@ember/owner";
import { click, render, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { centerOf } from "discourse/tests/helpers/ui-kit/drag-and-drop-helper";
import BoardsCard from "discourse/plugins/boards/discourse/components/boards-card";
import BoardsFabricators from "discourse/plugins/boards/discourse/lib/fabricators";

module("Integration | Component | BoardsCard", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.fabricators = new BoardsFabricators(getOwner(this));
    this.card = this.fabricators.card();
    this.board = this.fabricators.board();
    this.card.board_id = this.board.id;
  });

  test("renders basic card", async function (assert) {
    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );
    assert.dom(".discourse-boards-card").exists();
    assert.dom(".discourse-boards-card__title").hasText(this.card.title);
  });

  test("renders a floater card's Unicode title", async function (assert) {
    this.card.title = "Launch :rocket:";
    this.card.unicode_title = "Launch 🚀";

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom(".discourse-boards-card__title").hasText("Launch 🚀");
  });

  test("renders stored inline onebox data for a floater card", async function (assert) {
    this.card.title = "https://github.com/discourse/discourse/pull/42462";
    this.card.inline_onebox_data = {
      url: this.card.title,
      title: "FEATURE: Add ProseMirror tab support",
      css_class: "--gh-status-approved",
    };

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert
      .dom(".discourse-boards-card__title a.inline-onebox")
      .hasAttribute("href", this.card.title)
      .hasAttribute("target", "_blank")
      .hasClass("--gh-status-approved")
      .hasText("FEATURE: Add ProseMirror tab support");
  });

  test("renders a topic card's Unicode title", async function (assert) {
    this.card = this.fabricators.card({
      topic: {
        id: 42,
        title: "Topic :rocket:",
        unicode_title: "Topic 🚀",
      },
    });

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert
      .dom(".discourse-boards-card__title.discourse-boards-card__title--topic")
      .hasText("Topic");
    assert
      .dom('.discourse-boards-card__title--topic img.emoji[title="rocket"]')
      .exists();
  });

  test("unescapes emoji shortcodes remaining in a topic card's Unicode title", async function (assert) {
    this.card = this.fabricators.card({
      topic: {
        id: 42,
        title: "Funny topic :joy:",
        unicode_title: "Funny topic :joy:",
      },
    });

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert
      .dom('.discourse-boards-card__title--topic img.emoji[title="joy"]')
      .exists();
  });

  test("escapes topic card titles before unescaping emoji", async function (assert) {
    this.card = this.fabricators.card({
      topic: {
        id: 42,
        title: '<img src=x data-dangerous="true"> :joy:',
      },
    });

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
      </template>
    );

    assert.dom('[data-dangerous="true"]').doesNotExist();
    assert
      .dom('.discourse-boards-card__title--topic img.emoji[title="joy"]')
      .exists();
    assert
      .dom(".discourse-boards-card__title--topic")
      .includesText('<img src=x data-dangerous="true">');
  });

  test("suppresses column tags on floater cards", async function (assert) {
    this.card.tags = [
      { id: 1, name: "todo", slug: "todo" },
      { id: 2, name: "unrelated", slug: "unrelated" },
    ];
    this.columnTags = ["todo"];

    await render(
      <template>
        <BoardsCard
          @board={{this.board}}
          @card={{this.card}}
          @columnTags={{this.columnTags}}
        />
      </template>
    );

    assert.dom(".discourse-boards-card__tags").hasText("unrelated");
    assert.dom(".discourse-boards-card__tags").doesNotContainText("todo");
  });
});

module(
  "Integration | Component | BoardsCard | Discourse Assign",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.fabricators = new BoardsFabricators(getOwner(this));
      this.card = this.fabricators.card();
      this.board = this.fabricators.board();
      this.board.card_style = "detailed";
      this.card.board_id = this.board.id;
      this.currentUser.can_assign = true;
      this.siteSettings.assign_enabled = true;
      this.siteSettings.assign_statuses = "New|In progress|Done";
    });

    test("does not render assign button when assign_enabled is false", async function (assert) {
      this.siteSettings.assign_enabled = false;
      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert.dom(".discourse-boards-card__assign-btn").doesNotExist();
    });

    test("renders assign button for a floating card", async function (assert) {
      this.card.card_type = "floater";
      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert.dom(".discourse-boards-card__assign-btn").exists();
    });

    test("renders assign button for a topic card", async function (assert) {
      const topic = this.fabricators.coreFabricators.topic();
      this.card.card_type = "topic";
      this.card.topic_id = topic.id;
      this.card.topic = topic;

      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert.dom(".discourse-boards-card__assign-btn").exists();
    });

    test("does not offer assignment on an archived board", async function (assert) {
      this.board.archived = true;
      this.card = this.fabricators.card({
        topic: { id: 42, title: "Archived work" },
      });
      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert
        .dom(".discourse-boards-card__assign-btn")
        .doesNotExist("archived topic cards cannot be assigned");
    });

    test("does not render assignment for a closed topic card", async function (assert) {
      const topic = this.fabricators.coreFabricators.topic();
      topic.closed = true;
      this.card.card_type = "topic";
      this.card.topic_id = topic.id;
      this.card.topic = topic;
      topic.closed = true;
      await render(
        <template>
          <BoardsCard @board={{this.board}} @card={{this.card}} />
        </template>
      );
      assert.dom(".discourse-boards-card__assign-btn").doesNotExist();
    });

    test("edits a topic card through the shared menu and assignment modal", async function (assert) {
      this.siteSettings.assign_allow_multiple_topic_assignees = true;
      const assignments = [
        {
          id: 101,
          assigned_to_type: "User",
          assigned_to: {
            id: 1,
            username: "martin",
            avatar_template:
              "/letter_avatar_proxy/v4/letter/m/87869e/{size}.png",
          },
          note: "Review the release",
        },
        {
          id: 102,
          assigned_to_type: "Group",
          assigned_to: {
            id: 42,
            name: "reviewers",
            flair_url: "/uploads/default/original/1X/reviewers.png",
          },
          note: "Check the rollout",
        },
      ];
      this.card = this.fabricators.card({
        topic: {
          id: 42,
          title: "Topic card",
          topic_assignments: assignments,
          assignments: [
            {
              id: 101,
              username: "martin",
              target_type: "Topic",
              target_id: 42,
            },
          ],
          assigned_to_user: assignments[0].assigned_to,
        },
      });
      let saved;
      let refreshes = 0;
      const refresh = () => refreshes++;
      pretender.get("/assign/topics/42/assignments", () =>
        response({
          topic_assignments: assignments,
          can_add_multiple: true,
          max_assignments: 20,
          active_post_assignments: 0,
        })
      );
      pretender.put("/assign/topics/42/assignments", (request) => {
        saved = JSON.parse(request.requestBody);
        return response({ topic_assignments: assignments });
      });
      pretender.get("/assign/suggestions", () =>
        response({ suggestions: [], groups: [] })
      );

      await render(
        <template>
          <BoardsCard
            @board={{this.board}}
            @card={{this.card}}
            @onRefreshBoard={{refresh}}
          /><DMenus /><ModalContainer />
        </template>
      );
      await click(".discourse-boards-card__assign-trigger");

      assert
        .dom(".topic-assign-menu__note")
        .includesText(
          "Review the release",
          "the shared menu shows assignment notes"
        );
      assert
        .dom(".topic-assign-menu__group-avatar")
        .exists("the shared menu shows group avatars");
      await click("[data-menu-option-id='reassign'] .btn");
      assert
        .dom(".topic-assignments-editor__row")
        .exists(
          { count: 2 },
          "the topic modal opens for a Boards topic payload"
        );
      await formKit()
        .field("assignments.0.note")
        .fillIn("Reviewed on the board");
      await click(".d-modal__footer .btn-primary");

      assert.strictEqual(
        saved.assignments[0].note,
        "Reviewed on the board",
        "the edit is submitted to the topic assignment API"
      );
      assert.strictEqual(refreshes, 1, "saving refreshes the board");
      assert.dom(".d-modal").doesNotExist("the modal closes after saving");
    });

    test("assigns a group to a floater through the shared assignment editor", async function (assert) {
      this.card.card_type = "floater";
      let update;
      let includedGroups;
      const save = async (id, changes) => {
        update = { id, ...changes };
      };
      pretender.get("/assign/suggestions", () =>
        response({ suggestions: [], groups: [] })
      );
      pretender.get("/u/search/users", (request) => {
        includedGroups = request.queryParams.include_groups;
        return response({
          users: [],
          groups: [
            {
              name: "reviewers",
              flair_url: "/uploads/default/original/1X/reviewers.png",
            },
          ],
        });
      });

      await render(
        <template>
          <BoardsCard
            @board={{this.board}}
            @card={{this.card}}
            @onUpdateCard={{save}}
          /><DMenus /><ModalContainer />
        </template>
      );
      await click(".discourse-boards-card__assign-btn");
      const chooser = selectKit(".d-modal .email-group-user-chooser");
      await chooser.fillInFilter("reviewers");
      await chooser.selectRowByValue("reviewers");

      assert.strictEqual(
        includedGroups,
        "true",
        "floater searches include groups"
      );
      assert
        .dom(".topic-assignments-editor__group-avatar")
        .exists("the selected group shows its avatar");
      assert
        .dom(".topic-assignments-editor__person .d-icon-far-note-sticky")
        .doesNotExist("floater assignments do not offer unsupported notes");
      assert
        .dom(".d-modal .email-group-user-chooser")
        .doesNotExist("floaters keep a single user or group assignment");
      await click(".d-modal__footer .btn-primary");

      assert.deepEqual(
        update,
        { id: this.card.id, assigned_to_name: "reviewers" },
        "the group is saved to the floater card"
      );
      assert.dom(".d-modal").doesNotExist("saving closes the shared modal");
    });

    test("removes a floater group assignment using the shared menu", async function (assert) {
      this.card.card_type = "floater";
      this.card.assigned_to = {
        type: "Group",
        name: "reviewers",
        flair_url: "/uploads/default/original/1X/reviewers.png",
      };
      let changes;
      const save = async (_id, update) => {
        changes = update;
      };

      await render(
        <template>
          <BoardsCard
            @board={{this.board}}
            @card={{this.card}}
            @onUpdateCard={{save}}
          /><DMenus />
        </template>
      );
      await click(".discourse-boards-card__assign-trigger");

      assert
        .dom(".topic-assign-menu__group-avatar")
        .exists("the assigned group avatar appears in the shared menu");
      await click("[data-menu-option-id='unassign-card'] .btn");
      assert.deepEqual(
        changes,
        { assigned_to_name: null },
        "only the floater assignment is cleared"
      );
    });
  }
);

module("Integration | Component | BoardsCard | actions", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    const fabricators = new BoardsFabricators(getOwner(this));
    this.board = fabricators.board();
    this.card = fabricators.card({ board_id: this.board.id });
  });

  hooks.afterEach(function () {
    sinon.restore();
  });

  function setTouchFirst(owner, value) {
    sinon
      .stub(owner.lookup("service:capabilities"), "touchFirst")
      .get(() => value);
  }

  test("opens on right-click when the pointer can right-click", async function (assert) {
    setTouchFirst(this.owner, false);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
        <DMenus />
      </template>
    );

    assert
      .dom(".discourse-boards-card__actions-trigger")
      .doesNotExist("there is no actions button");

    await triggerEvent(".discourse-boards-card", "contextmenu", {
      ...centerOf(".discourse-boards-card"),
    });

    assert
      .dom("[data-content][data-identifier='boards-card-actions']")
      .exists("right-clicking the card opens its actions");
  });

  test("leaves right-click alone on links inside the card", async function (assert) {
    setTouchFirst(this.owner, false);
    this.card.title = "https://example.com/spec";
    this.card.inline_onebox_data = { url: this.card.title, title: "The spec" };

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
        <DMenus />
      </template>
    );
    await triggerEvent(".discourse-boards-card__title a", "contextmenu");

    assert
      .dom("[data-content][data-identifier='boards-card-actions']")
      .doesNotExist("the browser's link menu is kept");
  });

  test("shows an actions button on touch-first devices", async function (assert) {
    setTouchFirst(this.owner, true);

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
        <DMenus />
      </template>
    );
    await click(".discourse-boards-card__actions-trigger");

    assert
      .dom("[data-content][data-identifier='boards-card-actions']")
      .exists("tapping the button opens the card's actions");
  });

  test("offers no actions on a read-only board", async function (assert) {
    setTouchFirst(this.owner, true);
    this.board.can_write = false;

    await render(
      <template>
        <BoardsCard @board={{this.board}} @card={{this.card}} />
        <DMenus />
      </template>
    );

    assert
      .dom(".discourse-boards-card__actions-trigger")
      .doesNotExist("there is no actions button");

    await triggerEvent(".discourse-boards-card", "contextmenu", {
      ...centerOf(".discourse-boards-card"),
    });

    assert
      .dom("[data-content][data-identifier='boards-card-actions']")
      .doesNotExist("right-clicking opens nothing");
  });
});
