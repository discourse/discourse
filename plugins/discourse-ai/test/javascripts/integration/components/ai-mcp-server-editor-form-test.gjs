import Service from "@ember/service";
import { click, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import DiscourseURL from "discourse/lib/url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import AiMcpServerEditorForm from "discourse/plugins/discourse-ai/discourse/components/ai-mcp-server-editor-form";

class ToastsStub extends Service {
  success() {}
}

module("Integration | Component | AiMcpServerEditorForm", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.owner.unregister("service:toasts");
    this.owner.register("service:toasts", ToastsStub);

    const router = this.owner.lookup("service:router");
    router.replaceWith = async () => {};
    router.transitionTo = async () => {};

    this.secrets = [{ id: 1, name: "Microsoft token" }];
    this.mcpServers = { content: [] };
    this.savedPayload = null;
    this.model = {
      isNew: true,
      enabled: true,
      timeout_seconds: 30,
      oauth_status: "disconnected",
      oauth_client_metadata_url: "https://meta.example.com/discourse-ai.json",
      save: async (payload) => {
        this.savedPayload = payload;
        Object.assign(this.model, payload, { id: 42, isNew: false });
        return this.model;
      },
      destroyRecord: async () => {},
    };
  });

  test("preserves empty auth_scheme instead of defaulting to Bearer", async function (assert) {
    this.model.isNew = false;
    this.model.id = 42;
    this.model.name = "Data Commons";
    this.model.description = "Google Data Commons";
    this.model.url = "https://api.datacommons.org/mcp";
    this.model.auth_type = "header_secret";
    this.model.ai_secret_id = 1;
    this.model.auth_header = "X-API-Key";
    this.model.auth_scheme = "";

    await render(
      <template>
        <AiMcpServerEditorForm
          @mcpServers={{this.mcpServers}}
          @model={{this.model}}
          @secrets={{this.secrets}}
        />
      </template>
    );

    assert.form().field("auth_scheme").hasValue("");

    await formKit().submit();
    await settled();

    assert.strictEqual(
      this.savedPayload.auth_scheme,
      "",
      "submits empty auth_scheme, not Bearer"
    );
  });

  test("switching auth mode keeps the entered URL and reveals credential fields", async function (assert) {
    await render(
      <template>
        <AiMcpServerEditorForm
          @mcpServers={{this.mcpServers}}
          @model={{this.model}}
          @secrets={{this.secrets}}
        />
      </template>
    );

    assert.false(
      formKit().hasField("max_calls_per_turn"),
      "does not render a max calls per turn field"
    );
    assert
      .dom(
        '.form-kit__field[data-name="timeout_seconds"] .fk-d-tooltip__trigger'
      )
      .exists("shows a tooltip for the timeout field");

    await formKit().field("name").fillIn("Microsoft");
    await formKit().field("description").fillIn("This is a description");
    await formKit().field("url").fillIn("https://learn.microsoft.com/api/mcp");

    await formKit().field("auth_type").select("header_secret");
    await settled();

    assert.dom(".ai-secret-selector").exists("shows credential selector");
    assert.form().field("url").hasValue("https://learn.microsoft.com/api/mcp");

    await formKit().submit();
    await settled();

    assert.strictEqual(
      this.savedPayload.url,
      "https://learn.microsoft.com/api/mcp",
      "submits the entered URL"
    );
    assert.strictEqual(
      this.savedPayload.auth_type,
      "header_secret",
      "submits the selected auth type"
    );
  });

  test("starts OAuth via model.startOAuth and redirects to the returned authorization URL", async function (assert) {
    this.model.isNew = false;
    this.model.id = 42;
    this.model.name = "OAuth Docs";
    this.model.description = "OAuth MCP server";
    this.model.url = "https://docs.example.com/mcp";
    this.model.auth_type = "oauth";
    this.model.startOAuth = sinon
      .stub()
      .resolves({ authorization_url: "https://auth.example.com/authorize" });

    const redirectStub = sinon.stub(DiscourseURL, "redirectAbsolute");

    await render(
      <template>
        <AiMcpServerEditorForm
          @mcpServers={{this.mcpServers}}
          @model={{this.model}}
          @secrets={{this.secrets}}
        />
      </template>
    );

    await click(".form-kit__actions .btn-default:not(.btn-danger)");

    assert.true(
      this.model.startOAuth.calledOnce,
      "invokes POST startOAuth on the model"
    );
    assert.true(
      redirectStub.calledOnceWithExactly("https://auth.example.com/authorize"),
      "redirects to the returned authorization URL"
    );
  });

  module("a saved server", function (savedHooks) {
    const SERVERS_URL = "/admin/plugins/discourse-ai/ai-mcp-servers";
    const button = (label) =>
      findAll(".form-kit__actions .btn").find(
        (element) =>
          element.textContent.trim() ===
          i18n(`discourse_ai.mcp_servers.${label}`)
      );

    savedHooks.beforeEach(function () {
      this.transitionTo = sinon.stub(
        this.owner.lookup("service:router"),
        "transitionTo"
      );
      this.renderServer = async (attributes = {}) => {
        pretender.get(SERVERS_URL, () =>
          response({
            ai_mcp_servers: [
              {
                id: 1,
                name: "Docs",
                description: "Searches the docs",
                url: "https://docs.example.com/mcp",
                auth_type: "none",
                ...attributes,
              },
            ],
          })
        );
        const mcpServers = await this.owner
          .lookup("service:store")
          .findAll("ai-mcp-server");
        const model = mcpServers.content[0];
        await render(
          <template>
            <DialogHolder />
            <AiMcpServerEditorForm
              @mcpServers={{mcpServers}}
              @model={{model}}
              @secrets={{this.secrets}}
            />
          </template>
        );
      };
    });

    // parity: plugin-ai.mcp-servers.test.tools
    test("tests the values in the form and lists the tools found", async function (assert) {
      let sent;
      pretender.post(`${SERVERS_URL}/1/test.json`, (request) => {
        sent = JSON.parse(request.requestBody).ai_mcp_server;
        return response({
          tool_count: 2,
          protocol_version: "2026-01-01",
          tool_names: ["search", "fetch"],
        });
      });
      await this.renderServer();

      await formKit().field("url").fillIn("https://draft.example.com/mcp");
      await click(button("test"));

      assert.strictEqual(sent.url, "https://draft.example.com/mcp");
      assert.deepEqual(
        findAll(".ai-mcp-server-editor__test-result li").map((tool) =>
          tool.textContent.trim()
        ),
        ["search", "fetch"]
      );

      await formKit().field("url").fillIn("https://other.example.com/mcp");
      assert
        .dom(".ai-mcp-server-editor__test-result")
        .doesNotExist("the result was for another URL");
    });

    // parity: plugin-ai.mcp-servers.test.refused
    test("shows why the server couldn't be tested", async function (assert) {
      pretender.post(`${SERVERS_URL}/1/test.json`, () =>
        response(422, { errors: ["Connection refused"] })
      );
      await this.renderServer();

      await click(button("test"));

      assert.dom(".dialog-body").includesText("Connection refused");
      assert.dom(".ai-mcp-server-editor__test-result").doesNotExist();
    });

    // parity: plugin-ai.mcp-servers.oauth.invalid-params
    test("doesn't save OAuth parameters that aren't a JSON object", async function (assert) {
      await this.renderServer({
        auth_type: "oauth",
        oauth_authorization_params: { audience: "docs" },
      });

      await formKit().field("oauth_authorization_params").fillIn("audience");
      await formKit().submit();

      assert.dom(".dialog-body").hasText(
        i18n("discourse_ai.mcp_servers.oauth_json_object_required", {
          field: i18n("discourse_ai.mcp_servers.oauth_authorization_params"),
        })
      );
    });

    // parity: plugin-ai.mcp-servers.delete.confirm
    test("deletes the server once confirmed", async function (assert) {
      pretender.delete(`${SERVERS_URL}/1`, () => {
        assert.step("deleted");
        return response({});
      });
      await this.renderServer();

      await click(button("delete"));
      assert
        .dom(".dialog-body")
        .hasText(i18n("discourse_ai.mcp_servers.confirm_delete"));
      assert.verifySteps([], "waits for the answer");

      await click(".dialog-footer .btn-primary");
      assert.verifySteps(["deleted"]);
      assert.true(
        this.transitionTo.calledOnceWith(
          "adminPlugins.show.discourse-ai-tools.index"
        )
      );
    });
  });
});
