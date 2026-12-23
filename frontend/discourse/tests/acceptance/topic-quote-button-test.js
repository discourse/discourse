import { set } from "@ember/object";
import { getOwner } from "@ember/owner";
import { click, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import topicFixtures from "discourse/tests/fixtures/topic";
import { acceptance, selectText } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Topic - Quote button - logged in", function (needs) {
  needs.user();
  needs.settings({
    share_quote_visibility: "anonymous",
    share_quote_buttons: "twitter|email",
  });

  needs.pretender((server, helper) => {
    server.get("/inline-onebox", () =>
      helper.response({
        "inline-oneboxes": [
          {
            url: "http://www.example.com/57350945",
            title: "This is a great title",
          },
        ],
      })
    );
  });

  test("Does not show the quote share buttons by default", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await selectText("#post_5 blockquote");
    assert.dom(".insert-quote").exists("shows the quote button");
    assert
      .dom(`.btn[title='${i18n("share.email")}']`)
      .doesNotExist("does not show quote sharing");
  });

  test("Shows quote share buttons with the right site settings", async function (assert) {
    this.siteSettings.share_quote_visibility = "all";

    await visit("/t/internationalization-localization/280");
    await selectText("#post_5 blockquote");

    assert
      .dom(`.btn[title='${i18n("share.twitter")}']`)
      .exists("includes the twitter share button");
    assert
      .dom(`.btn[title='${i18n("share.email")}']`)
      .exists("includes the email share button");
  });

  test("Quoting a Onebox should not copy the formatting of the rendered Onebox", async function (assert) {
    await visit("/t/topic-for-group-moderators/2480");
    await selectText("#post_3 aside.onebox p");
    await click(".insert-quote");

    assert
      .dom(".d-editor-input")
      .hasValue(
        '[quote="group_moderator, post:3, topic:2480"]\nhttps://example.com/57350945\n[/quote]\n\n',
        "quote only contains a link"
      );
  });
});

acceptance("Closed Topic - Quote button - logged in", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    const topicResponse = cloneJSON(topicFixtures["/t/280/1.json"]);
    topicResponse.closed = true;
    topicResponse.details.can_create_post = false;

    server.get("/t/280.json", () => helper.response(topicResponse));
  });

  test("Shows quote button in closed topics", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await selectText("#post_1 .cooked p:first-child");
    assert.dom(".insert-quote").exists("shows the quote button");

    await click(".insert-quote");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^\s*Continuing the discussion from/,
        "quote action defaults to reply as new topic (since topic is closed)"
      );
  });
});

acceptance("Topic - Quote button - anonymous", function (needs) {
  needs.settings({
    share_quote_visibility: "anonymous",
    share_quote_buttons: "twitter|email",
  });

  test("Shows quote share buttons with the right site settings", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await selectText("#post_5 blockquote");

    assert
      .dom(`.btn[title='${i18n("share.twitter")}']`)
      .exists("includes the twitter share button");
    assert
      .dom(`.btn[title='${i18n("share.email")}']`)
      .exists("includes the email share button");
    assert.dom(".insert-quote").doesNotExist("does not show the quote button");
  });

  test("Shows nothing when visibility is disabled", async function (assert) {
    this.siteSettings.share_quote_visibility = "none";

    await visit("/t/internationalization-localization/280");
    await selectText("#post_5 blockquote");

    assert
      .dom(`.btn[title='${i18n("share.email")}']`)
      .doesNotExist("does not show quote sharing");
    assert.dom(".insert-quote").doesNotExist("does not show the quote button");
  });
});

acceptance("Topic - Quote button - keyboard shortcut", function (needs) {
  needs.user();

  test("Can use keyboard shortcut to quote selected text", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await selectText("#post_1 .cooked");
    await triggerKeyEvent(document, "keypress", "Q");
    assert.dom(".d-editor-input").exists("the editor is open");

    assert
      .dom(".d-editor-input")
      .hasValue(/Any plans to support/, "editor includes selected text");
  });
});

acceptance("Topic - Quote button - private contexts", function (needs) {
  needs.user();
  needs.settings({
    login_required: false,
    share_quote_visibility: "all",
    share_quote_buttons: "twitter|email",
  });

  test("quote sharing sources are disabled in a private context", async function (assert) {
    await visit("/t/internationalization-localization/280");
    const topic = getOwner(this).lookup("controller:topic").model;
    set(topic, "visible", false);

    await selectText("#post_5 blockquote");

    assert.dom(".quote-button").exists("shows the toolbar");
    assert
      .dom(`.btn[title='${i18n("share.private_context")}']`)
      .exists("shows the twitter button with an explanatory tooltip");
    assert
      .dom(`.btn[title='${i18n("share.private_context")}']`)
      .hasAttribute("aria-disabled", "true");
    assert
      .dom(`.btn[title='${i18n("share.private_context")}']`)
      .hasClass("disabled");
    assert
      .dom(`.btn[title='${i18n("share.email")}']`)
      .exists("email remains enabled");
    assert
      .dom(`.btn[title='${i18n("share.email")}']`)
      .doesNotHaveClass("disabled");
  });

  test("quote sharing sources are hidden when login is required", async function (assert) {
    this.siteSettings.login_required = true;

    await visit("/t/internationalization-localization/280");
    await selectText("#post_5 blockquote");

    assert
      .dom(`.btn[title='${i18n("share.twitter")}']`)
      .doesNotExist("does not show the twitter button");
    assert
      .dom(`.btn[title='${i18n("share.email")}']`)
      .exists("email is still available");
  });
});
