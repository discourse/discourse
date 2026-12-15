import { run } from "@ember/runloop";
import { click, find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import domFromString from "discourse/lib/dom-from-string";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Service | chat-message-oneboxes", function (hooks) {
  setupRenderingTest(hooks);

  test("only expands chat links with a cooked onebox marker", async function (assert) {
    this.currentUser.can_chat = true;
    this.siteSettings.chat_enabled = true;
    this.siteSettings.login_required = true;
    this.siteSettings.spoiler_enabled = true;

    const url = "/chat/c/-/2/149";
    const fullUrl = new URL(url, window.location.href).href;
    const anchor = `<a href="${fullUrl}">${fullUrl}</a>`;
    const quote = `
      <div class="chat-transcript" data-datetime="2026-11-26T10:00:00Z">
        <div class="chat-transcript-datetime"><a href="${url}"></a></div>
        <div class="chat-transcript-messages"><span class="spoiler">Quoted message</span></div>
      </div>`;
    const requests = [];
    pretender.get("/chat/api/message-oneboxes", (request) => {
      requests.push([
        ...new URL(request.url, window.location.href).searchParams,
      ]);
      return response(200, {
        oneboxes: [{ url, html: quote, title: "sam in #general" }],
      });
    });

    await render(
      <template>
        <div data-test-message-body></div>
      </template>
    );
    const body = find("[data-test-message-body]");
    const oneboxes = this.owner.lookup("service:chat-message-oneboxes");
    const renderCooked = (cooked) => {
      const [fragment] = domFromString(`<div>${cooked}</div>`);
      body.replaceChildren(fragment);
      run(() => oneboxes.decorate(fragment));
    };

    renderCooked(`<p>${anchor}</p>`);
    await settled();
    assert.deepEqual(requests, [], "an unmarked link needs no lookup");

    renderCooked(`
      <p>${anchor}</p>
      <div data-internal-chat-link="block">${anchor}</div>
      <p><a data-internal-chat-link="inline" href="${fullUrl}">${fullUrl}</a></p>
    `);
    await settled();
    assert.deepEqual(
      requests,
      [
        [
          ["include_media", "false"],
          ["links[][url]", url],
          ["links[][block]", "true"],
        ],
      ],
      "marked links share a lookup"
    );
    assert
      .dom(".chat-transcript-messages")
      .hasText("Quoted message", "the block marker renders a quote");
    assert
      .dom("a.inline-onebox")
      .hasText("sam in #general", "the inline marker renders a title");
    assert
      .dom("p:first-child a")
      .hasText(fullUrl, "the unmarked link stays plain");
    assert
      .dom(".chat-transcript [data-spoiler-state='blurred']")
      .exists("the quote's spoiler starts blurred");

    await click(".chat-transcript .spoiled");
    assert
      .dom(".chat-transcript [data-spoiler-state='revealed']")
      .exists("readers can reveal the spoiler");
  });
});
