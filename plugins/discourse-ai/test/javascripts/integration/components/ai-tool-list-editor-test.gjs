import Service from "@ember/service";
import {
  click,
  find,
  findAll,
  render,
  settled,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import AiToolListEditor from "discourse/plugins/discourse-ai/discourse/components/ai-tool-list-editor";
import chooseFile from "../../helpers/choose-file.js";

const IMPORT_URL = "/admin/plugins/discourse-ai/ai-tools/import.json";
const IMPORT_BUTTON = ".ai-tool-list-editor__import-button";

class AdminPluginNavManagerStub extends Service {
  currentPlugin = { name: "discourse-ai" };
}

class ModalStub extends Service {
  shownComponent = null;
  shownOptions = null;

  show(component, options) {
    this.shownComponent = component;
    this.shownOptions = options;
  }
}

const listedNames = () =>
  findAll(".ai-tool-list__name").map((name) => name.textContent.trim());

module("Integration | Component | AiToolListEditor", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.renderTools = async (ai_tools) => {
      pretender.get("/admin/plugins/discourse-ai/ai-tools", () =>
        response({ ai_tools, meta: { presets: [] } })
      );
      const tools = await this.owner.lookup("service:store").findAll("ai-tool");
      const { mcpServers } = this;
      await render(
        <template>
          <DialogHolder />
          <div class="page-header"></div>
          <AiToolListEditor @mcpServers={{mcpServers}} @tools={{tools}} />
        </template>
      );
    };

    this.owner.unregister("service:admin-plugin-nav-manager");
    this.owner.register(
      "service:admin-plugin-nav-manager",
      AdminPluginNavManagerStub
    );

    this.owner.unregister("service:modal");
    this.owner.register("service:modal", ModalStub);

    this.modal = this.owner.lookup("service:modal");
    this.tools = {
      content: [],
      resultSetMeta: { presets: [] },
    };
    this.mcpServers = {
      content: [
        {
          id: 1,
          name: "microsoft mcp",
          description: "Microsoft Learn tools",
          tool_count: 1,
          last_health_status: "healthy",
          tools: [
            {
              name: "microsoft_docs_search",
              title: "Microsoft Docs Search",
              description: "Search official Microsoft documentation.",
              parameters: [
                {
                  name: "query",
                  type: "string",
                  description: "Search query",
                  required: true,
                },
              ],
            },
          ],
        },
      ],
    };
  });

  test("clicking the MCP tool count opens the tools modal with tool details", async function (assert) {
    await render(
      <template>
        <AiToolListEditor
          @mcpServers={{this.mcpServers}}
          @tools={{this.tools}}
        />
      </template>
    );

    assert
      .dom(".ai-tool-list__mcp-tools-button")
      .hasText("1 tool", "renders the tool count as a button");

    await click(".ai-tool-list__mcp-tools-button");

    assert.strictEqual(
      this.modal.shownOptions.model.serverName,
      "microsoft mcp",
      "passes the server name to the modal"
    );
    assert.strictEqual(
      this.modal.shownOptions.model.tools[0].title,
      "Microsoft Docs Search",
      "passes tool metadata to the modal"
    );
    assert.strictEqual(
      this.modal.shownOptions.model.tools[0].parameters[0].name,
      "query",
      "passes tool parameter metadata to the modal"
    );
  });

  // parity: plugin-ai.tools.list.sorted
  test("lists tools and MCP servers by name", async function (assert) {
    this.mcpServers.content.push({ id: 2, name: "github mcp", tool_count: 0 });
    await this.renderTools([
      { id: 1, name: "Weather" },
      { id: 2, name: "calculator" },
    ]);

    assert.deepEqual(listedNames(), [
      "calculator",
      "Weather",
      "github mcp",
      "microsoft mcp",
    ]);
  });

  // parity: plugin-ai.tools.list.credentials
  test("shows which of a tool's credentials are missing", async function (assert) {
    await this.renderTools([
      {
        id: 1,
        name: "Weather",
        secret_contracts: [{ alias: "api_key" }, { alias: "account" }],
        secret_bindings: [{ alias: "api_key", ai_secret_id: 5 }],
      },
      { id: 2, name: "Calculator", secret_contracts: [] },
    ]);

    assert
      .dom("[data-tool-id='1'] .ai-tool-list__credential-badge--bound")
      .hasText("api_key");
    assert
      .dom("[data-tool-id='1'] .ai-tool-list__credential-badge--missing")
      .hasText(`account ${i18n("discourse_ai.tools.credential_not_set")}`);
    assert
      .dom("[data-tool-id='2'] .ai-tool-list__credential-badge")
      .doesNotExist();
  });

  // parity: plugin-ai.tools.list.new-mcp-server
  test("New MCP server opens its form", async function (assert) {
    const transitionTo = sinon.stub();
    this.owner.lookup("service:router").transitionTo = transitionTo;
    await this.renderTools([{ id: 1, name: "Weather" }]);

    await click(".ai-tool-list-editor__new-mcp-button");

    assert.true(
      transitionTo.calledOnceWith(
        "adminPlugins.show.discourse-ai-tools.mcp-server-new"
      )
    );
  });

  // parity: plugin-ai.tools.import.list
  test("adds an imported tool to the list", async function (assert) {
    let sent;
    pretender.post(IMPORT_URL, (request) => {
      sent = JSON.parse(request.requestBody);
      return response(201, { ai_tool: { id: 2, name: "Imported" } });
    });
    chooseFile('{"ai_tool":{"tool_name":"imported"}}');
    await this.renderTools([{ id: 1, name: "Weather" }]);

    await click(IMPORT_BUTTON);
    await waitFor("[data-tool-id='2']");

    assert.deepEqual(sent, { ai_tool: { tool_name: "imported" } });
    assert.dom("[data-tool-id]").exists({ count: 2 });
  });

  test("in the page header, import is a button until there's something in the list", async function (assert) {
    const pageHeaderActions = this.owner.lookup("service:page-header-actions");

    this.mcpServers.content = [];
    await this.renderTools([]);
    pageHeaderActions.slot = find(".page-header");
    await settled();
    assert.dom(`.page-header ${IMPORT_BUTTON}`).exists();
    assert.dom(".page-header .btn").exists({ count: 1 }, "adding is below");
    assert.dom(".ai-tool-list-editor__empty-new-button").exists();

    pageHeaderActions.slot = null;
    await this.renderTools([{ id: 1, name: "Weather" }]);
    pageHeaderActions.slot = find(".page-header");
    await settled();
    assert.dom(IMPORT_BUTTON).doesNotExist();
    await click(".d-page-actions__more");
    assert.dom(`.dropdown-menu ${IMPORT_BUTTON}`).exists();
  });

  // parity: plugin-ai.tools.import.conflict
  test("asks before an import overwrites a tool with the same name", async function (assert) {
    const sent = [];
    pretender.post(IMPORT_URL, (request) => {
      const payload = JSON.parse(request.requestBody);
      sent.push(payload);
      return payload.force
        ? response({
            ai_tool: { id: 1, name: "Weather", description: "New text" },
          })
        : response(409, { errors: ["Already exists"] });
    });
    chooseFile('{"ai_tool":{"tool_name":"weather"}}');
    await this.renderTools([
      { id: 1, name: "Weather", description: "Old text" },
    ]);

    await click(IMPORT_BUTTON);
    await waitFor(".dialog-body");

    assert
      .dom(".dialog-body")
      .hasText(i18n("discourse_ai.tools.import_error_conflict"));
    assert
      .dom("[data-tool-id='1'] .ai-tool-list__description")
      .hasText("Old text");

    await click(".dialog-footer .btn-primary");

    assert.true(sent[1].force);
    assert.dom("[data-tool-id]").exists({ count: 1 });
    assert
      .dom("[data-tool-id='1'] .ai-tool-list__description")
      .hasText("New text");
  });

  // parity: plugin-ai.tools.import.refused
  test("shows why the server refused an import", async function (assert) {
    pretender.post(IMPORT_URL, () =>
      response(422, { errors: ["Script can't be blank"] })
    );
    chooseFile('{"ai_tool":{"tool_name":"broken"}}');
    await this.renderTools([{ id: 1, name: "Weather" }]);

    await click(IMPORT_BUTTON);
    await waitFor(".dialog-body");

    assert.dom(".dialog-body").includesText("Script can't be blank");
    assert.dom("[data-tool-id]").exists({ count: 1 });
  });

  // parity: plugin-ai.tools.import.not-json
  test("says when the file to import isn't JSON", async function (assert) {
    chooseFile("name: Weather");
    await this.renderTools([{ id: 1, name: "Weather" }]);

    await click(IMPORT_BUTTON);
    await waitFor(".dialog-body");

    assert
      .dom(".dialog-body")
      .hasText(i18n("discourse_ai.tools.import_error_not_json"));
  });
});
