import { tracked } from "@glimmer/tracking";
import { render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import { hashtagAutocompleteOptions } from "discourse/lib/hashtag-autocomplete";
import ProsemirrorEditor from "discourse/static/prosemirror/components/prosemirror-editor";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | prosemirror-editor - hashtag context",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a slug resolved in one context isn't reused in another", async function (assert) {
      this.owner.lookup("service:site").hashtag_configurations = {
        "topic-composer": ["category", "tag"],
        "chat-composer": ["channel", "category"],
      };

      pretender.get("/hashtags", (request) => {
        const [first] = request.queryParams.order;
        return response(
          first === "channel"
            ? {
                channel: [
                  { type: "channel", ref: "shared-slug", text: "A channel" },
                ],
              }
            : {
                category: [
                  { type: "category", ref: "shared-slug", text: "A category" },
                ],
              }
        );
      });

      const context = tracked("chat-composer");

      await render(
        <template>
          {{#if context.value}}
            <ProsemirrorEditor
              @hashtagContext={{context.value}}
              @value="#shared-slug"
            />
          {{/if}}
        </template>
      );
      await waitFor("a.hashtag-cooked[data-processed='true']");
      assert.dom("a.hashtag-cooked").includesText("A channel");

      context.value = null;
      await settled();
      context.value = "topic-composer";
      await settled();
      await waitFor("a.hashtag-cooked[data-processed='true']");

      assert.dom("a.hashtag-cooked").includesText("A category");
    });

    test("search results from another context aren't reused", async function (assert) {
      this.owner.lookup("service:site").hashtag_configurations = {
        "topic-composer": ["category", "tag"],
        "chat-composer": ["channel", "category"],
      };

      pretender.get("/hashtags/search.json", () =>
        response({
          results: [
            { type: "channel", ref: "searched-slug", text: "A channel" },
          ],
        })
      );
      pretender.get("/hashtags", () =>
        response({
          category: [
            { type: "category", ref: "searched-slug", text: "A category" },
          ],
        })
      );

      await hashtagAutocompleteOptions(["channel", "category"]).dataSource(
        "searched"
      );

      await render(
        <template><ProsemirrorEditor @value="#searched-slug" /></template>
      );
      await waitFor("a.hashtag-cooked[data-processed='true']");

      assert.dom("a.hashtag-cooked").includesText("A category");
    });
  }
);
