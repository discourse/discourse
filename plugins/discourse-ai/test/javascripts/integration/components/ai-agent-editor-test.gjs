import { click, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import AiAgentEditor from "discourse/plugins/discourse-ai/discourse/components/ai-agent-editor";

const AGENTS_URL = "/admin/plugins/discourse-ai/ai-agents";
const CREATE_USER_BUTTON = ".ai-agent-editor__create-user";

module("Integration | Component | AiAgentEditor", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.transitionTo = sinon.stub(
      this.owner.lookup("service:router"),
      "transitionTo"
    );
    pretender.get("/groups/search.json", () => response([]));
    this.renderEditor = async (attributes = {}) => {
      pretender.get(AGENTS_URL, () =>
        response({
          ai_agents: [
            {
              id: 1,
              name: "Helper",
              description: "Helps",
              system_prompt: "Help people",
              enabled: true,
              can_have_bot_user: true,
              tools: [],
              examples: [],
              allowed_group_ids: [],
              rag_uploads: [],
              ...attributes,
            },
          ],
          meta: {
            tools: [
              { id: "native-web_search", name: "Web search", native: true },
              { id: "Read", name: "Read" },
            ],
            llms: [
              {
                id: 7,
                name: "Fast chat",
                supported_native_tools: ["web_search"],
              },
            ],
            settings: {},
          },
        })
      );
      const agents = await this.owner
        .lookup("service:store")
        .findAll("ai-agent");
      const model = agents.content[0];
      await render(
        <template>
          <DialogHolder />
          <AiAgentEditor @agents={{agents}} @model={{model}} />
        </template>
      );
    };
  });

  // parity: plugin-ai.agents.delete.confirm
  test("deletes the agent once confirmed", async function (assert) {
    pretender.delete(`${AGENTS_URL}/1`, () => {
      assert.step("deleted");
      return response({});
    });
    await this.renderEditor();

    await click(".form-kit__actions .btn-danger");
    assert
      .dom(".dialog-body")
      .hasText(i18n("discourse_ai.ai_agent.confirm_delete"));
    assert.verifySteps([], "waits for the answer");

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["deleted"]);
    assert.true(
      this.transitionTo.calledOnceWith(
        "adminPlugins.show.discourse-ai-agents.index"
      )
    );
  });

  test("a saved change lets the switches that needed it turn on", async function (assert) {
    const toggles = this.owner.lookup("service:admin-feature-toggles");
    toggles.values = { ai_post_image_captions_enabled: false };
    toggles.needsSetupReasons = {
      ai_post_image_captions_enabled: "No vision.",
    };
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: {} })
    );
    pretender.put(`${AGENTS_URL}/1`, () => response({}));
    await this.renderEditor();

    await formKit().field("description").fillIn("Sees images");
    await formKit().submit();

    assert.strictEqual(
      toggles.needsSetup("ai_post_image_captions_enabled"),
      undefined
    );
  });

  // parity: plugin-ai.agents.create-user
  test("creates a user for the agent", async function (assert) {
    pretender.post(`${AGENTS_URL}/1/create-user.json`, () =>
      response({
        user: { id: -5, username: "helper_bot", avatar_template: "/a.png" },
      })
    );
    await this.renderEditor();

    await click(CREATE_USER_BUTTON);

    assert.dom(CREATE_USER_BUTTON).doesNotExist();
    assert.dom(".ai-agent-editor__ai_bot_user").includesText("helper_bot");
  });

  // parity: plugin-ai.agents.create-user.refused
  test("shows why the agent didn't get a user", async function (assert) {
    pretender.post(`${AGENTS_URL}/1/create-user.json`, () =>
      response(422, { errors: ["Username is taken"] })
    );
    await this.renderEditor();

    await click(CREATE_USER_BUTTON);

    assert.dom(".dialog-body").includesText("Username is taken");
    assert.dom(CREATE_USER_BUTTON).exists();
  });

  // parity: plugin-ai.agents.edit.examples
  test("adds an example conversation", async function (assert) {
    await this.renderEditor({ examples: [["Hi", "Hello"]] });
    const examples = ".form-kit__collection > *";
    assert.dom(examples).exists({ count: 1 });

    await click(".ai-agent-editor__new_example");

    assert.dom(examples).exists({ count: 2 });
  });

  // parity: plugin-ai.agents.edit.remove-upload
  test("removing an uploaded document saves right away", async function (assert) {
    this.siteSettings.ai_embeddings_enabled = true;
    pretender.get(
      "/admin/plugins/discourse-ai/rag-document-fragments/files/status.json",
      () => response({})
    );
    let sent;
    pretender.put(`${AGENTS_URL}/1`, (request) => {
      sent = JSON.parse(request.requestBody).ai_agent;
      return response({ ai_agent: { id: 1 } });
    });
    await this.renderEditor({
      rag_uploads: [
        { id: 8, original_filename: "old.txt" },
        { id: 9, original_filename: "new.txt" },
      ],
    });

    await click(".rag-uploader__remove-file .btn");

    assert.deepEqual(
      sent.rag_uploads.map((upload) => upload.id),
      [9]
    );
    assert.deepEqual(
      findAll(".rag-uploader__uploads-list tr").map((row) =>
        row.textContent.includes("new.txt")
      ),
      [true]
    );
  });

  // parity: plugin-ai.agents.edit.native-tools
  test("drops a provider's own tools once the agent no longer insists on its model", async function (assert) {
    let sent;
    pretender.put(`${AGENTS_URL}/1`, (request) => {
      sent = JSON.parse(request.requestBody);
      return response({ ai_agent: { id: 1 } });
    });
    await this.renderEditor({
      tools: ["native-web_search", "Read"],
      default_llm_id: 7,
      force_default_llm: true,
    });

    await formKit().field("force_default_llm").toggle();
    await formKit().submit();

    assert.deepEqual(
      sent.ai_agent.tools.map((tool) => tool[0]),
      ["Read"]
    );
  });
});
