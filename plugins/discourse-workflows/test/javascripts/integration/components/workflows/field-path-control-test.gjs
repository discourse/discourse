import { trackedObject } from "@ember/reactive/collections";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import FieldPathControl from "discourse/plugins/discourse-workflows/admin/components/workflows/configurators/field-path-control";

const NODE = {
  clientId: "summarize",
  name: "Summarize",
  type: "action:summarize",
  typeVersion: "1.0",
  parameters: {},
};

const UPSTREAM = {
  clientId: "posts",
  name: "Posts",
  type: "action:post",
  typeVersion: "1.0",
  parameters: {},
};

const GRAPH = {
  nodes: [UPSTREAM, NODE],
  connections: [
    {
      sourceClientId: "posts",
      targetClientId: "summarize",
      sourceOutputIndex: 0,
      targetInputIndex: 0,
    },
  ],
  nodeTypes: [],
};

function buildSession() {
  return {
    lastExecutionRunData: {},
    pinnedItemsForNode(name) {
      if (name === "Posts") {
        return [{ json: { topic_id: 7, username: "ann", score: 5 } }];
      }
    },
  };
}

module(
  "Integration | Component | workflows field-path-control",
  function (hooks) {
    setupRenderingTest(hooks);

    test("single mode lists input paths and stores one", async function (assert) {
      const writes = [];
      this.node = NODE;
      this.nodes = GRAPH.nodes;
      this.connections = GRAPH.connections;
      this.nodeTypes = GRAPH.nodeTypes;
      this.session = buildSession();
      this.schema = { ui: {} };
      this.field = { value: "", set: (value) => writes.push(value) };

      await render(
        <template>
          <FieldPathControl
            @connections={{this.connections}}
            @field={{this.field}}
            @node={{this.node}}
            @nodes={{this.nodes}}
            @nodeTypes={{this.nodeTypes}}
            @schema={{this.schema}}
            @session={{this.session}}
          />
        </template>
      );

      const picker = selectKit(".workflows-field-path");
      await picker.expand();

      assert.deepEqual(
        picker.displayedContent().map((row) => row.name),
        ["topic_id", "username", "score"]
      );

      await picker.selectRowByValue("username");

      assert.deepEqual(writes, ["username"]);
    });

    test("multiple mode shows the stored list and appends to it", async function (assert) {
      const writes = [];
      this.node = NODE;
      this.nodes = GRAPH.nodes;
      this.connections = GRAPH.connections;
      this.nodeTypes = GRAPH.nodeTypes;
      this.session = buildSession();
      this.schema = { ui: { multiple: true } };
      this.field = {
        value: "topic_id, username",
        set: (value) => writes.push(value),
      };

      await render(
        <template>
          <FieldPathControl
            @connections={{this.connections}}
            @field={{this.field}}
            @node={{this.node}}
            @nodes={{this.nodes}}
            @nodeTypes={{this.nodeTypes}}
            @schema={{this.schema}}
            @session={{this.session}}
          />
        </template>
      );

      const picker = selectKit(".workflows-field-path");

      assert.strictEqual(picker.header().value(), "topic_id,username");

      await picker.expand();
      await picker.selectRowByValue("score");

      assert.deepEqual(writes, ["topic_id, username, score"]);
    });

    test("multiple mode keeps a stored path the input no longer offers", async function (assert) {
      this.node = NODE;
      this.nodes = GRAPH.nodes;
      this.connections = GRAPH.connections;
      this.nodeTypes = GRAPH.nodeTypes;
      this.session = buildSession();
      this.schema = { ui: { multiple: true } };
      this.field = { value: "vanished_field", set: () => {} };

      await render(
        <template>
          <FieldPathControl
            @connections={{this.connections}}
            @field={{this.field}}
            @node={{this.node}}
            @nodes={{this.nodes}}
            @nodeTypes={{this.nodeTypes}}
            @schema={{this.schema}}
            @session={{this.session}}
          />
        </template>
      );

      const picker = selectKit(".workflows-field-path");
      assert.strictEqual(picker.header().value(), "vanished_field");
    });

    module("with the new select controls", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        this.siteSettings.enable_new_select_controls = true;
        this.renderControl = (value, schema) => {
          const field = trackedObject({
            value,
            set(next) {
              this.value = next;
            },
          });
          const session = buildSession();

          return render(
            <template>
              <FieldPathControl
                @connections={{GRAPH.connections}}
                @field={{field}}
                @node={{NODE}}
                @nodes={{GRAPH.nodes}}
                @schema={{schema}}
                @session={{session}}
              />
            </template>
          ).then(() => field);
        };
      });

      test("one path is picked, typed or cleared", async function (assert) {
        const field = await this.renderControl("", { ui: {} });
        const picker = ".workflows-field-path";

        assert.dSelect(picker).hasNoSelection();
        assert
          .dom(`${picker} .d-select__clear`)
          .doesNotExist("an empty path is nothing to clear");

        await dSelect(picker).open();

        assert.dSelect(picker).hasOptions(["topic_id", "username", "score"]);

        await dSelect(picker).select("username");

        assert.strictEqual(field.value, "username");

        await dSelect(picker).search(" author.name ");
        await click("[role='option'].--create");

        assert.strictEqual(field.value, "author.name");
        assert.dSelect(picker).hasLabel("author.name");

        await dSelect(picker).clear();

        assert.strictEqual(field.value, "");
      });

      test("several paths are stored as one list, with those no longer offered", async function (assert) {
        const field = await this.renderControl("topic_id, vanished", {
          ui: { multiple: true },
        });
        const picker = ".workflows-field-path";

        assert
          .dom(`${picker} [data-value='vanished'] .d-select__chip-label`)
          .hasText("vanished");

        await dSelect(picker).select("score");

        assert.strictEqual(field.value, "topic_id, vanished, score");

        await dSelect(picker).remove("vanished");

        assert.strictEqual(field.value, "topic_id, score");
      });
    });
  }
);
