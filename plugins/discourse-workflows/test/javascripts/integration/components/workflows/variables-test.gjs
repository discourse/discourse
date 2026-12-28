import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import WorkflowVariables from "discourse/plugins/discourse-workflows/admin/components/workflows/variables";
import DiscourseWorkflowsWorkflow from "discourse/plugins/discourse-workflows/admin/models/discourse-workflows-workflow";

const BASE = "/admin/plugins/discourse-workflows/workflows/1/variables";
const WORKFLOW_STATE = {
  version_id: "draft-uuid",
  active_version_id: null,
  has_unpublished_changes: true,
};

function buildWorkflow(variables) {
  return DiscourseWorkflowsWorkflow.create({
    id: 1,
    activeVersionId: null,
    hasUnpublishedChanges: true,
    variables,
  });
}

function variable(attrs) {
  return {
    description: "",
    type_options: {},
    value: "",
    variable_type: "string",
    ...attrs,
  };
}

module(
  "Integration | Component | Workflows | WorkflowVariables",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.requests = [];
      this.record = (request) =>
        this.requests.push({
          method: request.method,
          url: request.url,
          params: Object.fromEntries(new URLSearchParams(request.requestBody)),
        });
    });

    test("lists each variable's key, readable value, type and reference", async function (assert) {
      const workflow = buildWorkflow([
        variable({
          id: 1,
          key: "notify",
          variable_type: "boolean",
          value: "true",
        }),
      ]);

      await render(
        <template><WorkflowVariables @workflow={{workflow}} /></template>
      );

      assert
        .dom(
          ".workflows-variables__row[data-item-id='1'] .d-table__overview-name"
        )
        .hasText("notify");
      assert
        .dom(".workflows-variables__row[data-item-id='1']")
        .includesText("Yes", "a boolean value reads as Yes or No")
        .includesText("Boolean", "the type is shown")
        .includesText("$workflow_vars.notify", "the reference can be copied");
    });

    test("renders a value as text, not markup", async function (assert) {
      const workflow = buildWorkflow([
        variable({
          id: 1,
          key: "banner",
          value: "<img src=x onerror=alert(1)>",
        }),
      ]);

      await render(
        <template><WorkflowVariables @workflow={{workflow}} /></template>
      );

      assert
        .dom(".workflows-variables__row[data-item-id='1'] img")
        .doesNotExist("the value does not render as an executable element");
      assert
        .dom(".workflows-variables__row[data-item-id='1']")
        .includesText(
          "<img src=x onerror=alert(1)>",
          "it renders as inert text"
        );
    });

    test("shows the publish notice only once the workflow has variables", async function (assert) {
      const empty = buildWorkflow([]);
      const withVariable = buildWorkflow([
        variable({ id: 1, key: "priority" }),
      ]);

      await render(
        <template><WorkflowVariables @workflow={{empty}} /></template>
      );
      assert
        .dom(".workflows-variables-publish-notice")
        .doesNotExist("an empty list has nothing to publish");

      await render(
        <template><WorkflowVariables @workflow={{withVariable}} /></template>
      );
      assert
        .dom(".workflows-variables-publish-notice")
        .exists("pending variable changes can be published");
    });

    test("adds a variable with its value", async function (assert) {
      const workflow = buildWorkflow([]);
      const created = variable({ id: 3, key: "greeting" });

      pretender.post(`${BASE}.json`, (request) => {
        this.record(request);
        return response(201, { variable: created, workflow: WORKFLOW_STATE });
      });
      pretender.put(`${BASE}/3/value.json`, (request) => {
        this.record(request);
        return response({
          variable: { ...created, value: "hello" },
          workflow: WORKFLOW_STATE,
        });
      });

      await render(
        <template>
          <WorkflowVariables @workflow={{workflow}} /><ModalContainer />
        </template>
      );

      await click(".workflows-empty-state .btn-primary");
      await formKit(".workflows-variable-modal form")
        .field("key")
        .fillIn("greeting");
      await formKit(".workflows-variable-modal form")
        .field("value")
        .fillIn("hello");
      await formKit(".workflows-variable-modal form").submit();

      assert.deepEqual(
        this.requests.map(({ method, url }) => `${method} ${url}`),
        [`POST ${BASE}.json`, `PUT ${BASE}/3/value.json`],
        "creates the definition, then saves the value"
      );
      assert.strictEqual(this.requests[1].params.value, "hello");
      assert.dom(".workflows-variable-modal").doesNotExist("the modal closes");
      assert
        .dom(".workflows-variables__row[data-item-id='3']")
        .includesText("hello", "the new variable is listed with its value");
    });

    test("rejects a key another variable already uses", async function (assert) {
      const workflow = buildWorkflow([variable({ id: 1, key: "taken" })]);

      await render(
        <template>
          <WorkflowVariables @workflow={{workflow}} /><ModalContainer />
        </template>
      );

      await click(".workflows-admin-table__toolbar .btn-primary");
      await formKit(".workflows-variable-modal form")
        .field("key")
        .fillIn("taken");
      await formKit(".workflows-variable-modal form").submit();

      assert
        .form(".workflows-variable-modal form")
        .field("key")
        .hasError("A variable with this key already exists.");
    });

    test("clears an old value before changing a variable's type", async function (assert) {
      const existing = variable({
        id: 1,
        key: "limit",
        variable_type: "integer",
        value: "5",
      });
      const workflow = buildWorkflow([existing]);

      pretender.put(`${BASE}/1/value.json`, (request) => {
        this.record(request);
        const params = new URLSearchParams(request.requestBody);
        return response({
          variable: {
            ...existing,
            variable_type: this.requests.length > 1 ? "string" : "integer",
            value: params.get("value"),
          },
          workflow: WORKFLOW_STATE,
        });
      });
      pretender.put(`${BASE}/1.json`, (request) => {
        this.record(request);
        return response({
          variable: { ...existing, variable_type: "string", value: "" },
          workflow: WORKFLOW_STATE,
        });
      });

      await render(
        <template>
          <WorkflowVariables @workflow={{workflow}} /><ModalContainer />
        </template>
      );

      await click(
        ".workflows-variables__row[data-item-id='1'] .workflows-variables__edit"
      );
      await formKit(".workflows-variable-modal form")
        .field("variable_type")
        .select("string");
      await formKit(".workflows-variable-modal form")
        .field("value")
        .fillIn("five");
      await formKit(".workflows-variable-modal form").submit();

      assert.deepEqual(
        this.requests.map(({ method, url, params }) => [
          `${method} ${url}`,
          params.value ?? params.variable_type,
        ]),
        [
          [`PUT ${BASE}/1/value.json`, ""],
          [`PUT ${BASE}/1.json`, "string"],
          [`PUT ${BASE}/1/value.json`, "five"],
        ],
        "the integer value is cleared before the type changes, then the new value is saved"
      );
      assert
        .dom(".workflows-variables__row[data-item-id='1']")
        .includesText("five")
        .includesText("String");
    });
  }
);
