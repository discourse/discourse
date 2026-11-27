import { run } from "@ember/runloop";
import { find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import domFromString from "discourse/lib/dom-from-string";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Service | chat-message-oneboxes", function (hooks) {
  setupRenderingTest(hooks);

  test("keeps an outgoing quote visible through acknowledgement and processing", async function (assert) {
    this.currentUser.can_chat = true;
    this.siteSettings.chat_enabled = true;
    this.siteSettings.login_required = true;

    const url = "/chat/c/-/2/149";
    const fullUrl = new URL(url, window.location.href).href;
    const anchor = `<a href="${fullUrl}">${fullUrl}</a>`;
    const quote = `
      <div class="chat-transcript" data-datetime="2026-11-26T10:00:00Z">
        <div class="chat-transcript-datetime"><a href="${url}"></a></div>
        <div class="chat-transcript-messages">Quoted message</div>
      </div>`;
    let requests = 0;
    pretender.post("/chat/api/message-oneboxes", () => {
      requests++;
      return response(200, {
        oneboxes: requests === 1 ? [{ url, html: quote }] : [],
      });
    });

    await render(
      <template>
        <div data-test-message-body></div>
      </template>
    );
    const body = find("[data-test-message-body]");
    const oneboxes = this.owner.lookup("service:chat-message-oneboxes");
    const message = { processed: false };
    const renderCooked = (cooked) => {
      const [fragment] = domFromString(`<div>${cooked}</div>`);
      body.replaceChildren(fragment);
      run(() => oneboxes.decorate(fragment, message));
    };

    renderCooked(`<p>${anchor}</p>`);
    await settled();
    assert
      .dom(".chat-transcript-messages")
      .hasText("Quoted message", "the staged message expands");

    renderCooked(`<p>${anchor}</p>`);
    assert
      .dom(".chat-transcript-messages")
      .exists("the acknowledged message has its quote immediately");

    message.processed = true;
    const processed = `<div data-internal-chat-link="block">${anchor}</div>`;
    renderCooked(processed);
    assert
      .dom(".chat-transcript-messages")
      .exists("the processed message has its quote immediately");
    assert.strictEqual(requests, 1, "all send updates share one lookup");

    renderCooked(processed);
    await settled();
    assert.strictEqual(requests, 2, "a later render checks permissions again");
    assert.dom(".chat-transcript").doesNotExist("a denied preview stays plain");
  });
});
