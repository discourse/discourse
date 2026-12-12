import { trackedObject } from "@ember/reactive/collections";
import { find, focus, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AssignUserForm from "discourse/plugins/discourse-assign/discourse/components/assign-user-form";

module("Integration | Component | AssignUserForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/assign/suggestions", () =>
      response({
        suggestions: [],
        groups: [],
      })
    );
  });

  test("searches assignees for the target and assigns groups as groups", async function (assert) {
    let params;
    pretender.get("/assign/search", (request) => {
      params = request.queryParams;
      return response({
        users: [{ username: "searched_user" }],
        groups: [{ name: "searched_team" }],
      });
    });
    const model = trackedObject({ targetId: 42, targetType: "Post" });
    const formApi = {};
    const onSubmit = () => {};
    const assigneeChooser = selectKit("#assignee-chooser");

    await render(
      <template>
        <AssignUserForm
          @formApi={{formApi}}
          @model={{model}}
          @onSubmit={{onSubmit}}
        />
      </template>
    );
    await assigneeChooser.fillInFilter("searched");

    assert.strictEqual(params.term, "searched");
    assert.strictEqual(params.target_id, "42");
    assert.strictEqual(params.target_type, "Post");
    assert.deepEqual(
      assigneeChooser.displayedContent().map((row) => row.id),
      ["searched_user", "searched_team"]
    );

    await assigneeChooser.selectRowByValue("searched_team");

    assert.strictEqual(model.group_name, "searched_team");
    assert.strictEqual(model.username, null);
  });

  for (const modifier of ["metaKey", "ctrlKey"]) {
    test(`${modifier}+Enter submits from the assignee picker and note`, async function (assert) {
      const model = trackedObject({
        username: "eviltrout",
        targetType: "Post",
      });
      const formApi = {};
      let submissions = 0;
      const onSubmit = () => submissions++;

      await render(
        <template>
          <AssignUserForm
            @formApi={{formApi}}
            @model={{model}}
            @onSubmit={{onSubmit}}
          />
        </template>
      );

      await focus("#assignee-chooser-header");
      await triggerKeyEvent("#assignee-chooser-header", "keydown", "Enter", {
        [modifier]: true,
      });
      assert.strictEqual(
        submissions,
        1,
        "submits once from the assignee picker"
      );

      await focus("#assign-modal-note");
      await triggerKeyEvent("#assign-modal-note", "keydown", "Enter");
      assert.strictEqual(
        submissions,
        1,
        "plain Enter in the note does not submit"
      );

      await triggerKeyEvent("#assign-modal-note", "keydown", "Enter", {
        [modifier]: true,
      });
      assert.strictEqual(submissions, 2, "submits once from the note");
    });

    test(`${modifier}+Enter requires an assignee`, async function (assert) {
      const model = trackedObject({ targetType: "Post" });
      const formApi = {};
      let submitted = false;
      const onSubmit = () => (submitted = true);

      await render(
        <template>
          <AssignUserForm
            @formApi={{formApi}}
            @model={{model}}
            @onSubmit={{onSubmit}}
          />
        </template>
      );

      await triggerKeyEvent(
        "#assignee-chooser .filter-input",
        "keydown",
        "Enter",
        {
          [modifier]: true,
        }
      );

      assert.false(submitted, "does not submit without an assignee");
      assert
        .dom(".assignee-error .error-label")
        .hasText(
          i18n("discourse_assign.assign_modal.choose_assignee"),
          "shows the assignee validation error"
        );
    });
  }

  module("with the new select controls", function (nestedHooks) {
    const ASSIGNEE = "#assignee-chooser";

    nestedHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.submissions = 0;
      this.searches = [];
      pretender.get("/assign/suggestions", ({ queryParams }) => {
        this.searches.push(queryParams);
        return response({
          suggestions: [
            { username: "night_owl", name: "Night Owl" },
            { username: "ada", name: "Ada" },
          ],
          groups: [{ name: "bike_crew", full_name: "Bike crew" }],
        });
      });
      pretender.get("/assign/search", ({ queryParams }) => {
        this.searches.push(queryParams);
        return response({
          users: [{ username: "searched_user" }],
          groups: [{ name: "searched_team" }],
        });
      });
      pretender.get("/u/search/users", () =>
        response({ users: [{ username: "ada", name: "Ada" }] })
      );
      this.renderForm = (model) => {
        const formApi = {};
        const onSubmit = () => this.submissions++;

        return render(
          <template>
            <AssignUserForm
              @formApi={{formApi}}
              @model={{model}}
              @onSubmit={{onSubmit}}
            />
          </template>
        );
      };
    });

    test("offers the target's suggestions, then searches for its assignees", async function (assert) {
      const model = trackedObject({ targetId: 42, targetType: "Post" });
      await this.renderForm(model);

      await dSelect(ASSIGNEE).open();

      assert
        .dSelect(ASSIGNEE)
        .hasOptions(["night_owl", "ada", "bike_crew"], "in the server's order");

      await dSelect(ASSIGNEE).search("searched");

      assert.dSelect(ASSIGNEE).hasOptions(["searched_user", "searched_team"]);
      assert.deepEqual(this.searches, [
        { target_id: "42", target_type: "Post" },
        { target_id: "42", target_type: "Post", term: "searched" },
      ]);

      await dSelect(ASSIGNEE).select("searched_team");

      assert.strictEqual(model.group_name, "searched_team");
      assert.strictEqual(model.username, null);
      assert.true(model.isEdited);

      await dSelect(ASSIGNEE).search("searched");
      await dSelect(ASSIGNEE).select("searched_user");

      assert.strictEqual(model.username, "searched_user");
      assert.strictEqual(model.group_name, null);
    });

    test("opens the list only when nobody is assigned", async function (assert) {
      await this.renderForm(
        trackedObject({ targetId: 42, targetType: "Post" })
      );

      assert.dSelect(ASSIGNEE).isOpen();
      assert.dom(ASSIGNEE).isFocused();

      await this.renderForm(
        trackedObject({ username: "ada", targetId: 42, targetType: "Post" })
      );

      assert.dSelect(ASSIGNEE).isClosed();
    });

    for (const modifier of ["metaKey", "ctrlKey"]) {
      test(`${modifier}+Enter submits from the assignee and the status`, async function (assert) {
        this.siteSettings.enable_assign_status = true;
        this.siteSettings.assign_statuses = "New|Riding|Done";
        const model = trackedObject({ username: "ada", targetType: "Post" });
        await this.renderForm(model);

        assert.dSelect(ASSIGNEE).hasName("ada");
        assert.dom("#assign-status").hasText("New");

        await dSelect("#assign-status").select("Riding");

        assert.strictEqual(model.status, "Riding");

        await dSelect(ASSIGNEE).open();
        await triggerKeyEvent(ASSIGNEE, "keydown", "Enter", {
          [modifier]: true,
        });

        assert.strictEqual(this.submissions, 1);
        assert.strictEqual(model.username, "ada", "no option is picked");

        await triggerKeyEvent("#assign-status", "keydown", "Enter", {
          [modifier]: true,
        });

        assert.strictEqual(this.submissions, 2);
      });
    }

    test("says that an assignee is missing", async function (assert) {
      await this.renderForm(trackedObject({ targetType: "Post" }));
      const error = ".assignee-error .error-label";

      assert.dom(ASSIGNEE).doesNotHaveAria("invalid", "true");

      await triggerKeyEvent(ASSIGNEE, "keydown", "Enter", { ctrlKey: true });

      assert.strictEqual(this.submissions, 0);
      assert
        .dom(error)
        .hasText(i18n("discourse_assign.assign_modal.choose_assignee"));
      assert
        .dom(ASSIGNEE)
        .hasAria("invalid", "true")
        .hasAria("describedby", new RegExp(`(^| )${find(error).id}( |$)`));
    });
  });
});
