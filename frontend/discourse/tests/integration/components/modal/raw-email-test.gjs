import {
  click,
  find,
  focus,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import RawEmail from "discourse/components/modal/raw-email";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | Modal | RawEmail", function (hooks) {
  setupRenderingTest(hooks);

  async function openModal(owner, model) {
    await render(<template><ModalContainer /></template>);
    owner.lookup("service:modal").show(RawEmail, { model });
    await settled();
  }

  const toolbar = ".incoming-email-modal__toolbar";
  const downloadButton = `${toolbar} button[title="${i18n("raw_email.download")}"]`;
  const menuTrigger =
    '[data-trigger][data-identifier="incoming-email-actions"]';

  test("shows selectable message source and a standalone link for the HTML part", async function (assert) {
    const email = {
      raw_email: "Subject: Test\n\nMessage source",
      text_part: "Plain text",
      html_part: "<p>Formatted text</p>",
    };
    pretender.get("/posts/42/raw-email.json", () => response(email));
    await openModal(this.owner, { id: 42 });

    assert
      .dom(".modal-close")
      .isFocused("focus stays on Close as the message loads");
    find(toolbar).style.width = "48rem";
    assert
      .dom('[role="tab"][aria-selected="true"]')
      .hasText(
        i18n("post.raw_email.displays.raw.button"),
        "Raw is the selected tab"
      );
    assert
      .dom('[role="tabpanel"] textarea[readonly]')
      .hasValue(email.raw_email, "Raw contains the stored source");
    await click('[data-d-tab="text_part"]');
    assert
      .dom("textarea[readonly]")
      .hasValue(email.text_part, "Text contains the decoded text part");

    await click('[data-d-tab="html_part"]');
    assert
      .dom("iframe[sandbox='']")
      .hasAttribute(
        "src",
        "/posts/42/raw-email/preview",
        "the sandboxed frame loads the protected preview"
      )
      .doesNotHaveAttribute(
        "srcdoc",
        "the frame uses the preview response policy"
      );
    await waitFor(`${toolbar} a[target='_blank']`);
    assert.dom(downloadButton).exists("download sits next to the tabs");
    assert
      .dom(`${toolbar} a[target='_blank']`)
      .hasAttribute(
        "href",
        "/posts/42/raw-email/preview",
        "the separate tab uses the protected post URL"
      );
  });

  test("groups the two HTML actions in a narrow toolbar and keeps a single download direct", async function (assert) {
    const download = sinon.stub(HTMLAnchorElement.prototype, "click");
    pretender.get("/posts/42/raw-email.json", () =>
      response({
        raw_email: "Subject: Test\n\nMessage source",
        html_part: "<p>Formatted text</p>",
      })
    );
    await openModal(this.owner, { id: 42 });
    find(toolbar).style.width = "20rem";

    await click('[data-d-tab="html_part"]');
    await waitFor(menuTrigger);
    await click(menuTrigger);
    assert
      .dom(".dropdown-menu button")
      .hasText(i18n("raw_email.download"), "the menu offers the download");
    assert
      .dom(".dropdown-menu a[target='_blank']")
      .hasAttribute(
        "href",
        "/posts/42/raw-email/preview",
        "the menu retains the native new-tab link"
      );

    await triggerKeyEvent(".dropdown-menu button", "keydown", "Enter");
    assert.true(download.calledOnce, "Enter downloads the message once");
    assert
      .dom(".dropdown-menu")
      .doesNotExist("the menu closes after a keyboard download");
    await click('[data-d-tab="raw"]');
    assert.dom(downloadButton).exists("the only action is directly accessible");
    assert.dom(menuTrigger).doesNotExist("a single action needs no menu");
  });

  test("preserves the focused action when the toolbar changes layout", async function (assert) {
    pretender.get("/posts/42/raw-email.json", () =>
      response({ raw_email: "Message source", html_part: "<p>Message</p>" })
    );
    await openModal(this.owner, { id: 42 });
    const bar = find(toolbar);
    const openHtml = `${toolbar} a[target='_blank']`;
    bar.style.width = "48rem";
    await click('[data-d-tab="html_part"]');
    await waitFor(openHtml);
    await focus(openHtml);

    bar.style.width = "20rem";
    await waitFor(menuTrigger);
    assert.dom(menuTrigger).isFocused();

    bar.style.width = "48rem";
    await waitFor(openHtml);
    assert.dom(openHtml).isFocused();

    bar.style.width = "20rem";
    await waitFor(menuTrigger);
    await click(menuTrigger);
    await focus(".dropdown-menu button");
    bar.style.width = "48rem";
    await waitFor(openHtml);
    assert
      .dom(downloadButton)
      .isFocused("the focused menu item becomes the direct action");
  });

  test("distinguishes a pending or failed request from a missing email", async function (assert) {
    let pending;
    pretender.get(
      "/posts/42/raw-email.json",
      (request) => {
        pending = request;
        return [
          503,
          { "Content-Type": "application/json" },
          JSON.stringify({ errors: ["Service unavailable"] }),
        ];
      },
      true
    );

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(RawEmail, { model: { id: 42 } });
    await waitFor('.incoming-email-modal [role="status"]');
    assert.dom(".d-modal__body").hasText(i18n("loading"));
    await waitUntil(() => pending);
    pretender.resolve(pending);
    await settled();
    assert
      .dom(".incoming-email-modal .alert-error")
      .includesText("Service unavailable");
    const announcements = this.owner.lookup("service:a11y").announcementHistory;
    assert.strictEqual(
      announcements.length,
      1,
      "announces the loading failure once"
    );
    assert.strictEqual(
      announcements[0].type,
      "assertive",
      "announces the loading failure assertively"
    );
    assert.true(
      announcements[0].text.includes("Service unavailable"),
      "includes the server error in the announcement"
    );
    assert
      .dom(".d-modal__body")
      .doesNotIncludeText(i18n("raw_email.not_available"));
  });

  test("downloads the stored message when the review queue supplies only raw source", async function (assert) {
    const rawEmail =
      "From: sender@example.com\r\nSubject: café\r\n\r\nMessage body";
    const createUrl = sinon.spy(URL, "createObjectURL");
    const download = sinon.stub(HTMLAnchorElement.prototype, "click");
    await openModal(this.owner, { rawEmail });

    await click(downloadButton);

    const blob = createUrl.lastCall.args[0];
    assert.strictEqual(
      blob.type,
      "message/rfc822",
      "the download is an email file"
    );
    assert.strictEqual(
      await blob.text(),
      rawEmail,
      "the source preserves its headers, line endings and body"
    );
    assert.strictEqual(
      download.lastCall.thisValue.download,
      "incoming-email.eml",
      "a queued message has a filename without a post ID"
    );
    assert
      .dom("a[target='_blank']")
      .doesNotExist("raw-only messages have no HTML preview link");
  });

  test("shows the unavailable state when no source was retained", async function (assert) {
    await openModal(this.owner, { rawEmail: null });
    assert
      .dom(".d-modal__body")
      .includesText(
        i18n("raw_email.not_available"),
        "the missing message is explained"
      );
    assert.dom(toolbar).doesNotExist("there are no format tabs or actions");
  });
});
