import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import {
  click,
  fillIn,
  find,
  findAll,
  focus,
  render,
  select,
  settled,
  triggerKeyEvent,
  waitFor,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AiAgent from "discourse/plugins/discourse-ai/discourse/admin/models/ai-agent";
import AiAgentListEditor from "discourse/plugins/discourse-ai/discourse/components/ai-agent-list-editor";
import chooseFile from "../../helpers/choose-file.js";

const IMPORT_URL = "/admin/plugins/discourse-ai/ai-agents/import.json";
const IMPORT_BUTTON = ".ai-agent-list-editor__import-button";

class AdminPluginNavManagerStub extends Service {
  currentPlugin = { name: "discourse-ai" };
}

const listedAgents = () =>
  findAll(".ai-agent-list__name").map((name) => name.textContent.trim());

module("Integration | Component | AiAgentListEditor", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.owner.unregister("service:admin-plugin-nav-manager");
    this.owner.register(
      "service:admin-plugin-nav-manager",
      AdminPluginNavManagerStub
    );

    this.renderAgents = async (ai_agents) => {
      pretender.get("/admin/plugins/discourse-ai/ai-agents", () =>
        response({ ai_agents })
      );
      const agents = await this.owner
        .lookup("service:store")
        .findAll("ai-agent");
      await render(
        <template>
          <DialogHolder /><AiAgentListEditor @agents={{agents}} />
        </template>
      );
    };
  });

  // parity: plugin-ai.agents.list.filter-feature
  test("lists only the agents a chosen feature uses", async function (assert) {
    await this.renderAgents([
      {
        id: 1,
        name: "Summarizer",
        features: [{ id: 1, module_name: "summarization" }],
      },
      { id: 2, name: "Helper", features: [{ id: 2, module_name: "bot" }] },
      { id: 3, name: "Unused", features: [] },
    ]);

    assert.deepEqual(
      findAll(".d-filter-controls__dropdown option").map((option) =>
        option.textContent.trim()
      ),
      [
        i18n("discourse_ai.ai_agent.filters.all_features"),
        i18n("discourse_ai.features.bot.name"),
        i18n("discourse_ai.features.summarization.name"),
      ],
      "offers only features that use an agent"
    );

    await select(".d-filter-controls__dropdown", "summarization");

    assert.deepEqual(listedAgents(), ["Summarizer"]);
  });

  // parity: plugin-ai.agents.list.filter-text
  test("finds agents by name or description", async function (assert) {
    await this.renderAgents([
      { id: 1, name: "Summarizer", description: "Shortens topics" },
      { id: 2, name: "Helper", description: "Answers questions" },
    ]);

    await fillIn(".d-filter-controls__input", "summ");
    assert.deepEqual(listedAgents(), ["Summarizer"]);

    await fillIn(".d-filter-controls__input", "questions");
    assert.deepEqual(listedAgents(), ["Helper"]);
  });

  // parity: plugin-ai.agents.list.layout
  test("keeps the chosen card layout the next time the list opens", async function (assert) {
    const agents = [{ id: 1, name: "Helper" }];
    await this.renderAgents(agents);
    assert.dom(".ai-agent-list-editor.--layout-table").exists();

    await click("[data-identifier='agent-list-layout']");
    await click(".dropdown-menu .btn:has(.d-icon-table)");

    assert.dom(".ai-agent-list-editor.--layout-card").exists();

    await this.renderAgents(agents);

    assert.dom(".ai-agent-list-editor.--layout-card").exists();
  });

  // parity: plugin-ai.agents.list.external-status
  test("tells whether each external agent is set up", async function (assert) {
    const setup = {
      feature_enabled: true,
      bot_available: true,
      api_keys: { global: true, last_used_at: "2026-12-01T00:00:00Z" },
    };
    const external = (id, attrs) => ({
      id,
      name: `External ${id}`,
      external_bot: true,
      enabled: true,
      setup,
      ...attrs,
    });
    await this.renderAgents([
      external(1),
      external(2, { enabled: false }),
      external(3, { setup: { ...setup, api_keys: { global: false } } }),
      external(4, { setup: { ...setup, api_keys: { global: true } } }),
    ]);

    assert.deepEqual(
      findAll(".ai-agent-list__external-bot .d-pill").map((pill) =>
        pill.textContent.trim()
      ),
      ["active", "disabled", "needs_setup", "key_unused"].map((status) =>
        i18n(`discourse_ai.ai_agent.external.list_status.${status}`)
      )
    );
  });

  // parity: plugin-ai.agents.import.list
  test("adds an imported agent to the top of the list", async function (assert) {
    let sent;
    pretender.post(IMPORT_URL, (request) => {
      sent = JSON.parse(request.requestBody);
      return response(201, { ai_agent: { id: 2, name: "Imported" } });
    });
    chooseFile('{"agent":{"name":"Imported"}}');
    await this.renderAgents([{ id: 1, name: "Helper" }]);

    await click(".d-page-actions__more");
    await click(IMPORT_BUTTON);
    await waitFor("[data-agent-id='2']");

    assert.deepEqual(sent, { agent: { name: "Imported" } });
    assert.deepEqual(listedAgents(), ["Imported", "Helper"]);
  });

  // parity: plugin-ai.agents.import.conflict
  test("asks before an import overwrites an agent with the same name", async function (assert) {
    const sent = [];
    pretender.post(IMPORT_URL, (request) => {
      const payload = JSON.parse(request.requestBody);
      sent.push(payload);
      return payload.force
        ? response({
            ai_agent: { id: 1, name: "Helper", description: "New text" },
          })
        : response(422, { errors: ["Agent already exists"], conflicts: {} });
    });
    chooseFile('{"agent":{"name":"Helper"}}');
    await this.renderAgents([
      { id: 1, name: "Helper", description: "Old text" },
    ]);

    await click(".d-page-actions__more");
    await click(IMPORT_BUTTON);
    await waitFor(".dialog-body");

    assert
      .dom(".dialog-body")
      .includesText(
        i18n("discourse_ai.ai_agent.import_error_conflict", { name: "Helper" })
      )
      .includesText("Agent already exists");
    assert.dom(".ai-agent-list__description").hasText("Old text");

    await click(".dialog-footer .btn-primary");

    assert.true(sent[1].force);
    assert.deepEqual(listedAgents(), ["Helper"], "replaces the listed agent");
    assert.dom(".ai-agent-list__description").hasText("New text");
  });

  // parity: plugin-ai.agents.import.missing-subagents
  test("names the subagents an import needs first", async function (assert) {
    pretender.post(IMPORT_URL, () =>
      response(422, {
        errors: ["Missing subagents"],
        conflicts: { subagents: ["Researcher", "Writer"] },
      })
    );
    chooseFile('{"agent":{"name":"Lead"}}');
    await this.renderAgents([{ id: 1, name: "Helper" }]);

    await click(".d-page-actions__more");
    await click(IMPORT_BUTTON);
    await waitFor(".dialog-body");

    assert.dom(".dialog-body").hasText(
      i18n("discourse_ai.ai_agent.import_error_missing_subagents", {
        names: "Researcher, Writer",
      })
    );
    assert
      .dom(".dialog-footer .btn")
      .exists({ count: 1 }, "does not offer to overwrite");
  });

  // parity: plugin-ai.agents.import.failed
  test("shows why an import failed", async function (assert) {
    pretender.post(IMPORT_URL, () =>
      response(400, { errors: ["Unknown agent format"] })
    );
    chooseFile('{"agent":{"name":"Imported"}}');
    await this.renderAgents([{ id: 1, name: "Helper" }]);

    await click(".d-page-actions__more");
    await click(IMPORT_BUTTON);
    await waitFor(".dialog-body");

    assert.dom(".dialog-body").includesText("Unknown agent format");
    assert.deepEqual(listedAgents(), ["Helper"]);
  });

  // parity: plugin-ai.agents.import.not-json
  test("says when the file to import isn't JSON", async function (assert) {
    chooseFile("name: Helper");
    await this.renderAgents([{ id: 1, name: "Helper" }]);

    await click(".d-page-actions__more");
    await click(IMPORT_BUTTON);
    await waitFor(".dialog-body");
    await settled();

    assert
      .dom(".dialog-body")
      .hasText(i18n("discourse_ai.ai_agent.import_error_not_json"));
    assert.deepEqual(listedAgents(), ["Helper"]);
  });
});

const LAYOUT = ".ai-agent-list-editor__layout";
const LAYOUT_KEY = "ai-agent-list-layout";

function layoutName(layout) {
  return `${i18n("discourse_ai.layout.label")}, ${i18n(
    `discourse_ai.layout.${layout}`
  )}`;
}

module(
  "Integration | Component | AiAgentListEditor | layout",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.keyValueStore = this.owner.lookup("service:key-value-store");
      this.keyValueStore.remove(LAYOUT_KEY);
      this.wide = tracked(true);
      const wide = this.wide;
      // A medium screen is also a small one; without `sm` the site reports a mobile view.
      sinon.stub(this.owner.lookup("service:capabilities"), "viewport").value({
        sm: true,
        get md() {
          return wide.value;
        },
      });
      this.agents = {
        content: [
          AiAgent.create({
            id: 1,
            name: "Helper",
            description: "Answers questions",
            enabled: true,
            features: [],
          }),
        ],
      };
    });

    hooks.afterEach(function () {
      this.keyValueStore.remove(LAYOUT_KEY);
    });

    test("keeps today's menu without new select controls", async function (assert) {
      const agents = this.agents;
      await render(
        <template><AiAgentListEditor @agents={{agents}} /></template>
      );

      assert
        .dom(".fk-d-menu__trigger[data-identifier='agent-list-layout']")
        .exists();
      assert.dom(LAYOUT).doesNotExist();
    });

    module("with new select controls", function (flagHooks) {
      flagHooks.beforeEach(function () {
        this.siteSettings.enable_new_select_controls = true;
      });

      test("shows only the current layout's icon, and is named by the layout", async function (assert) {
        const agents = this.agents;
        await render(
          <template><AiAgentListEditor @agents={{agents}} /></template>
        );

        assert.dSelect(LAYOUT).hasValue("table");
        assert.dom(LAYOUT).hasAria("label", layoutName("table"));
        assert.dom(`${LAYOUT} .d-icon-discourse-table`).exists();
        assert.dSelect(LAYOUT).hasLabel("");
      });

      test("lists both layouts with their icons", async function (assert) {
        const agents = this.agents;
        await render(
          <template><AiAgentListEditor @agents={{agents}} /></template>
        );
        const layout = dSelect(LAYOUT);
        await layout.open();

        assert.dSelect(layout).hasOptions(["table", "card"]);
        assert
          .dSelect(layout)
          .hasOptionNames([
            i18n("discourse_ai.layout.table"),
            i18n("discourse_ai.layout.card"),
          ]);
        assert
          .dom(".d-icon-discourse-table", layout.optionElement("table"))
          .exists();
        assert.dom(".d-icon-table", layout.optionElement("card")).exists();
      });

      test("stores the picked layout and lays the list out with it", async function (assert) {
        const agents = this.agents;
        await render(
          <template><AiAgentListEditor @agents={{agents}} /></template>
        );
        await dSelect(LAYOUT).select("card");

        assert.strictEqual(this.keyValueStore.get(LAYOUT_KEY), "card");
        assert.dom(".ai-agent-list-editor.--layout-card").exists();
        assert.dom(`${LAYOUT} .d-icon-table`).exists();
      });

      test("starts at the stored layout", async function (assert) {
        this.keyValueStore.set({ key: LAYOUT_KEY, value: "card" });
        const agents = this.agents;
        await render(
          <template><AiAgentListEditor @agents={{agents}} /></template>
        );

        assert.dSelect(LAYOUT).hasValue("card");
        assert.dom(".ai-agent-list-editor.--layout-card").exists();
      });

      test("opens under the trigger, lined up with its end", async function (assert) {
        const agents = this.agents;
        await render(
          <template><AiAgentListEditor @agents={{agents}} /></template>
        );
        await dSelect(LAYOUT).open();

        assert
          .dom(find("[role='listbox']").closest("[data-placement]"))
          .hasAttribute("data-placement", "bottom-end");
      });

      test("keeps the layout when Backspace is pressed on it", async function (assert) {
        const agents = this.agents;
        await render(
          <template><AiAgentListEditor @agents={{agents}} /></template>
        );
        await dSelect(LAYOUT).select("card");
        await focus(LAYOUT);
        await triggerKeyEvent(LAYOUT, "keydown", "Backspace");

        assert.dSelect(LAYOUT).hasValue("card");
      });

      test("is only offered on a medium or wider screen", async function (assert) {
        this.wide.value = false;
        const agents = this.agents;
        await render(
          <template><AiAgentListEditor @agents={{agents}} /></template>
        );

        assert.dom(LAYOUT).doesNotExist();
      });
    });
  }
);

module(
  "Integration | Component | AiAgentListEditor | feature filter",
  function (hooks) {
    setupRenderingTest(hooks);

    test("picks a feature from a typeahead with the new select controls", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const agents = {
        content: [
          AiAgent.create({
            id: 1,
            name: "Helper",
            description: "Answers questions",
            enabled: true,
            features: [{ module_name: "bot" }],
          }),
        ],
      };

      await render(
        <template><AiAgentListEditor @agents={{agents}} /></template>
      );

      assert
        .dom(".d-filter-controls__dropdown")
        .hasClass("--typeahead", "the feature list grows with the site");
    });
  }
);
