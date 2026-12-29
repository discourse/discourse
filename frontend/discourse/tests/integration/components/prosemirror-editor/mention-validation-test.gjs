import { tracked } from "@glimmer/tracking";
import { render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import ProsemirrorEditor from "discourse/static/prosemirror/components/prosemirror-editor";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | ProsemirrorEditor | mention validation",
  function (hooks) {
    setupRenderingTest(hooks);

    test("mention warnings escape text values", async function (assert) {
      const bodies = [];
      let view;
      const onSetup = (editor) => {
        view = editor.view;
      };
      const onMentionWarning = (body) => bodies.push(body);
      pretender.get("/composer/mentions", () =>
        response({
          users: ["user & name"],
          user_reasons: { "user & name": "category & topic" },
          groups: {
            "small & group": { user_count: 1 },
            "large & group": { user_count: 5 },
            "limited & group": { user_count: 10, notified_count: 10 },
            "hidden & group": { user_count: 1, notified_count: 1 },
          },
          group_reasons: { "hidden & group": "not_mentionable" },
          max_users_notified_per_group_mention: 5,
        })
      );
      await render(
        <template>
          <ProsemirrorEditor
            @onMentionWarning={{onMentionWarning}}
            @onSetup={{onSetup}}
            @value=""
          />
        </template>
      );

      const names = [
        "user & name",
        "small & group",
        "large & group",
        "limited & group",
        "hidden & group",
      ];
      view.dispatch(
        view.state.tr.insert(
          1,
          names.map((name) => view.state.schema.nodes.mention.create({ name }))
        )
      );
      await settled();

      assert.strictEqual(bodies.length, names.length);
      assert.true(bodies[0].includes("category &amp; topic"));
      for (const [index, name] of names.slice(1).entries()) {
        assert.true(
          bodies[index + 1].includes(name.replace("&", "&amp;")),
          `escapes the label for ${name}`
        );
      }
      for (const [index, name] of names.slice(1, 4).entries()) {
        assert.true(
          bodies[index + 1].includes(
            `/g/${name.replace("&", "&amp;")}/members`
          ),
          `escapes the link for ${name}`
        );
      }
    });

    test("a late lookup preserves replacement text and validates new mentions", async function (assert) {
      const value = tracked("");
      let pendingRequest;
      pretender.get(
        "/composer/mentions",
        (request) => {
          pendingRequest = request;
          return response({ users: [], groups: {} });
        },
        true
      );
      await render(
        <template><ProsemirrorEditor @value={{value.value}} /></template>
      );

      value.value = "@beforeedit tail";
      await waitUntil(() => pendingRequest);
      pretender.get("/composer/mentions", () =>
        response({ users: [], groups: {} })
      );
      value.value = "fixed @afteredit";
      await waitUntil(() => this.element.textContent.includes("fixed"));
      pretender.resolve(pendingRequest);
      await settled();

      assert
        .dom(".ProseMirror p")
        .hasText("fixed @afteredit", "later edits survive validation");
      assert
        .dom(".ProseMirror a.mention")
        .doesNotExist("the new invalid mention is also validated");
    });
  }
);
