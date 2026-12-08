import { tracked } from "@glimmer/tracking";
import { render, settled, waitFor, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import ProsemirrorEditor from "discourse/static/prosemirror/components/prosemirror-editor";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | prosemirror-editor - hashtag context",
  function (hooks) {
    setupRenderingTest(hooks);

    test("a late lookup preserves the newer hashtag at the same position", async function (assert) {
      this.owner.lookup("service:site").hashtag_configurations = {
        "chat-composer": ["channel"],
      };
      const requests = [];
      pretender.get(
        "/hashtags",
        (request) => {
          const [ref] = request.queryParams.slugs;
          requests.push(request);
          return response({ channel: [{ type: "channel", ref, text: ref }] });
        },
        true
      );
      const value = tracked("");
      await render(
        <template>
          <ProsemirrorEditor
            @hashtagContext="chat-composer"
            @value={{value.value}}
          />
        </template>
      );

      value.value = "#old-channel";
      await waitUntil(() => requests.length === 1);
      value.value = "#new-channel";
      await waitUntil(() => requests.length === 2);
      pretender.resolve(requests[1]);
      await waitFor("a.hashtag-cooked[data-processed='true']");
      pretender.resolve(requests[0]);
      await settled();

      assert
        .dom("a.hashtag-cooked")
        .hasAttribute(
          "data-name",
          "new-channel",
          "the draft retains the new channel"
        );
      assert
        .dom("a.hashtag-cooked")
        .hasText("new-channel", "the link still displays the new channel");
    });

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
  }
);
