import { fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import User from "discourse/models/user";
import topicFixtures from "discourse/tests/fixtures/topic";
import {
  joinChannel,
  leaveChannel,
  presentUserIds,
} from "discourse/tests/helpers/presence-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const BOT = {
  id: 123,
  username: "external_bot",
  avatar_template: "/images/avatar.png",
};
const CHANNEL = "/discourse-presence/reply/12";
const FOOTER_PRESENCE = ".topic-footer-presence .presence-users";
const COMPOSER_PRESENCE = ".docked-composer__header .presence-users";
const COMPOSER_INPUT = ".ai-bot-docked-composer .d-editor-input";

acceptance("External bot reply presence", function (needs) {
  needs.user({ ai_enabled_agents: [] });
  needs.settings({
    discourse_ai_enabled: true,
    ai_bot_enabled: true,
    ai_bot_enable_docked_composer: true,
    presence_enabled: true,
  });
  needs.pretender((server, helper) => {
    server.get("/t/12.json", () =>
      helper.response({
        ...cloneJSON(topicFixtures["/t/12/1.json"]),
        is_bot_pm: true,
        is_external_bot_pm: true,
        ai_agent_id: 1,
      })
    );
  });

  test("shows reply presence above the docked composer for viewers without agent access", async function (assert) {
    await visit("/t/pm-for-testing/12");
    await joinChannel(CHANNEL, BOT);

    assert
      .dom(COMPOSER_PRESENCE)
      .exists("shows the bot in the composer header");
    assert.dom(FOOTER_PRESENCE).doesNotExist("renders the indicator only once");

    await leaveChannel(CHANNEL, BOT);

    assert.dom(COMPOSER_PRESENCE).doesNotExist("clears the indicator");
  });

  test("uses the footer when the docked composer is disabled", async function (assert) {
    this.siteSettings.ai_bot_enable_docked_composer = false;
    await visit("/t/pm-for-testing/12");
    await joinChannel(CHANNEL, BOT);

    assert.dom(FOOTER_PRESENCE).exists("shows the bot in the footer");
    assert
      .dom(COMPOSER_PRESENCE)
      .doesNotExist("renders the indicator only once");
  });

  test("publishes typing presence while writing a docked reply", async function (assert) {
    await visit("/t/pm-for-testing/12");
    assert.deepEqual(
      presentUserIds(CHANNEL),
      [],
      "opening the composer is quiet"
    );

    await fillIn(COMPOSER_INPUT, "I'm writing a reply.");
    assert.deepEqual(
      presentUserIds(CHANNEL),
      [User.current().id],
      "typing publishes reply presence"
    );
    assert.dom(COMPOSER_PRESENCE).doesNotExist("filters out your own presence");

    await fillIn(COMPOSER_INPUT, "");
    assert.deepEqual(
      presentUserIds(CHANNEL),
      [],
      "clearing the reply leaves presence"
    );

    await fillIn(COMPOSER_INPUT, "Draft to restore");
    await visit("/");
    assert.deepEqual(
      presentUserIds(CHANNEL),
      [],
      "leaving the PM clears presence"
    );

    await visit("/t/pm-for-testing/12");
    assert
      .dom(COMPOSER_INPUT)
      .hasValue("Draft to restore", "restores the draft");
    assert.deepEqual(presentUserIds(CHANNEL), [], "restoring a draft is quiet");
  });

  test("respects hide presence in the docked composer", async function (assert) {
    User.current().set("user_option.hide_presence", true);
    await visit("/t/pm-for-testing/12");
    await fillIn(COMPOSER_INPUT, "I'm writing a private draft.");

    assert.deepEqual(
      presentUserIds(CHANNEL),
      [],
      "keeps reply presence hidden"
    );
  });
});
