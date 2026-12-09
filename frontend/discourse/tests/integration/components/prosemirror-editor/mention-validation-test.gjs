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
