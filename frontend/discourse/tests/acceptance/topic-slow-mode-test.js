import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { cloneJSON } from "discourse/lib/object";
import topicFixtures from "discourse/tests/fixtures/topic";
import {
  acceptance,
  publishToMessageBus,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Topic - Slow Mode - enabled", function (needs) {
  let topic2Overrides = {};
  let postCreateError = null;

  needs.user();
  needs.pretender((server, helper) => {
    const enabledTopicJson = () => {
      const json = cloneJSON(topicFixtures["/t/130.json"]);
      json.id = 1;
      json.slug = "a-topic-with-enabled-slow-mode";
      json.archetype = "regular";
      json.slow_mode_seconds = 600;
      json.slow_mode_enabled_until = "2040-01-01T04:00:00.000Z";
      json.slow_mode_allowed_groups = [{ id: 11, name: "trust_level_1" }];
      json.slow_mode_notice = "<p>Keep it constructive.</p>";
      json.slow_mode_notice_raw = "Keep it constructive.";
      json.slow_mode_restricted = false;
      return json;
    };

    const topic2Json = () => {
      const json = cloneJSON(topicFixtures["/t/130.json"]);
      json.id = 2;
      json.slug = "a-topic-with-disabled-slow-mode";
      json.archetype = "regular";
      json.slow_mode_seconds = 0;
      json.slow_mode_enabled_until = null;
      json.details.can_create_post = true;

      for (const [key, value] of Object.entries(topic2Overrides)) {
        if (key === "details") {
          for (const [detailKey, detailValue] of Object.entries(value)) {
            // `undefined` mimics the server omitting a permission it doesn't grant
            if (detailValue === undefined) {
              delete json.details[detailKey];
            } else {
              json.details[detailKey] = detailValue;
            }
          }
        } else {
          json[key] = value;
        }
      }

      return json;
    };

    server.get("/t/1.json", () => helper.response(enabledTopicJson()));
    server.get("/t/1/:post_number.json", () =>
      helper.response(enabledTopicJson())
    );
    server.get("/t/2.json", () => helper.response(topic2Json()));
    server.get("/t/2", () => helper.response(topic2Json()));
    server.post("/posts", () => {
      if (postCreateError) {
        return helper.response(422, {
          action: "create_post",
          errors: [postCreateError],
        });
      }

      return helper.response({
        action: "create_post",
        post: {
          id: 99999,
          post_number: 3,
          topic_id: 1,
          topic_slug: "a-topic-with-enabled-slow-mode",
          created_at: new Date().toISOString(),
          cooked: "<p>A thoughtful reply.</p>",
          username: "eviltrout",
        },
      });
    });
  });

  needs.hooks.beforeEach(() => {
    topic2Overrides = {};
    postCreateError = null;
  });

  test("the slow mode dialog pre-fills active settings and topic shows hourglass and banner", async function (assert) {
    updateCurrentUser({ moderator: true });

    await visit("/t/a-topic-with-enabled-slow-mode/1");

    assert
      .dom("#topic-title .topic-status.--slow-mode .d-icon-hourglass-start")
      .exists("renders hourglass icon before title");
    assert
      .dom(".slow-mode-notice")
      .exists("renders banner notice")
      .includesText("Keep it constructive.");
    assert
      .dom(".slow-mode-notice__fact.--restricted")
      .hasText("Members of trust_level_1 can reply");

    await click(".slow-mode-notice__edit");

    assert
      .dom('select[name="duration"]')
      .hasValue("600", "slow mode interval is pre-filled");
    assert
      .dom('select[name="ends"]')
      .hasValue("custom", "ends select switches to custom for active timer");
    assert.dom('input[name="customDate"]').exists("date picker is rendered");
    assert.dom('input[name="customTime"]').exists("time picker is rendered");
    assert
      .dom(".slow-mode-modal__limit-groups-toggle")
      .hasAttribute("aria-checked", "true", "group limit toggle is on");
    assert
      .dom(".slow-mode-modal__show-notice-toggle")
      .hasAttribute("aria-checked", "true", "show notice toggle is on");
    assert
      .dom(".slow-mode-modal__submit")
      .hasText(i18n("topic.slow_mode_update.update"));
    assert
      .dom(".slow-mode-modal__disable")
      .hasText(i18n("topic.slow_mode_update.turn_off"));
  });

  test("shows 'Enable' when disabled and shows toast after non-staff member posts reply", async function (assert) {
    updateCurrentUser({ moderator: true });
    await visit("/t/a-topic-with-disabled-slow-mode/2");
    await click(".toggle-admin-menu");
    await click(".topic-admin-slow-mode button");

    assert
      .dom('select[name="duration"]')
      .hasValue("3600", "defaults to 1 hour");
    assert
      .dom('select[name="ends"]')
      .hasValue("never", "defaults to until turned off");
    assert
      .dom(".slow-mode-modal__submit")
      .hasText(i18n("topic.slow_mode_update.enable"));
    assert.dom(".slow-mode-modal__disable").doesNotExist();

    await click(".d-modal__footer .btn-transparent");

    updateCurrentUser({
      admin: false,
      moderator: false,
      trust_level: 1,
    });
    await visit("/t/a-topic-with-enabled-slow-mode/1");
    const toasts = this.owner.lookup("service:toasts");
    const successToast = sinon.spy(toasts.success);
    sinon.replaceGetter(toasts, "success", () => successToast);

    await click("#topic-footer-buttons .create");
    await fillIn(".d-editor-input", "A thoughtful reply on this topic.");
    await click("#reply-control .create");

    assert.true(successToast.calledOnce, "shows reply posted toast");
    const toastOptions = successToast.firstCall.args[0];
    assert.strictEqual(toastOptions.data.icon, "hourglass-start");
    assert.strictEqual(toastOptions.data.title, "Reply posted");
    assert.true(
      toastOptions.data.message.includes(
        "Slow mode is on. You can post here again at"
      ),
      "toast message tells user when they can post again"
    );
    assert
      .dom(".slow-mode-heading")
      .includesText(
        "You can post again in",
        "updates bottom status to cooldown immediately after posting"
      );
  });

  test("updates topic view and open composer live via MessageBus and surfaces server slow mode errors", async function (assert) {
    updateCurrentUser({
      admin: false,
      moderator: false,
      trust_level: 1,
    });

    await visit("/t/a-topic-with-disabled-slow-mode/2");

    assert.dom("#topic-title .topic-status.--slow-mode").doesNotExist();
    assert.dom(".slow-mode-notice").doesNotExist();
    assert.dom("#topic-footer-buttons .create").exists();

    await click("#topic-footer-buttons .create");
    await fillIn(
      ".d-editor-input",
      "Drafting a reply before slow mode turns on."
    );

    // Slow mode enabled with group restriction + notice
    topic2Overrides = {
      slow_mode_seconds: 600,
      slow_mode_enabled_until: "2040-01-01T04:00:00.000Z",
      slow_mode_allowed_groups: [{ id: 12, name: "trust_level_2" }],
      slow_mode_notice: "<p>Moderators enabled slow mode.</p>",
      slow_mode_restricted: true,
      details: { can_create_post: undefined },
    };

    await publishToMessageBus("/topic/2", { reload_topic: true });

    assert
      .dom("#topic-title .topic-status.--slow-mode")
      .exists("title hourglass appears live");
    assert
      .dom(".slow-mode-notice")
      .exists("banner appears live")
      .includesText("Moderators enabled slow mode.");
    assert
      .dom(".slow-mode-heading")
      .includesText(
        "Only members of trust_level_2 can reply while slow mode is on",
        "bottom status updates live"
      );
    assert
      .dom("#topic-footer-buttons .create")
      .doesNotExist("reply button hides live when restricted");
    assert
      .dom(".composer-popup.slow-mode-composer-message")
      .exists("composer popup appears live")
      .includesText("Only members of trust_level_2 can reply right now.");
    assert
      .dom("#reply-control .create")
      .isDisabled("composer submit button disables live when restricted");

    // Slow mode updated: restriction lifted, user is in cooldown
    topic2Overrides = {
      slow_mode_seconds: 600,
      slow_mode_enabled_until: null,
      slow_mode_allowed_groups: [],
      slow_mode_notice: "<p>Cooldown only now.</p>",
      slow_mode_restricted: false,
      user_last_posted_at: new Date(Date.now() - 60_000).toISOString(),
      details: { can_create_post: true },
    };

    await publishToMessageBus("/topic/2", { reload_topic: true });

    assert
      .dom("#topic-footer-buttons .create")
      .exists("reply button returns live when restriction lifted");
    assert
      .dom(".slow-mode-notice")
      .includesText("Cooldown only now.", "banner notice updates live");
    assert
      .dom(".composer-popup.slow-mode-composer-message")
      .includesText("Keep writing, your draft is saved.")
      .includesText("Cooldown only now.");
    assert
      .dom("#reply-control .create.--slow-mode-wait")
      .isDisabled("composer submit button shows live cooldown countdown")
      .includesText("Reply in");

    // Slow mode disabled (serializer omits slow_mode detail keys)
    topic2Overrides = {
      slow_mode_seconds: 0,
      slow_mode_enabled_until: null,
      details: { can_create_post: true },
    };

    await publishToMessageBus("/topic/2", { reload_topic: true });

    assert
      .dom("#topic-title .topic-status.--slow-mode")
      .doesNotExist("title hourglass clears live");
    assert.dom(".slow-mode-notice").doesNotExist("banner clears live");
    assert.dom(".slow-mode-heading").doesNotExist("bottom status clears live");
    assert
      .dom(".composer-popup.slow-mode-composer-message")
      .doesNotExist("composer popup clears live");
    assert
      .dom("#reply-control .create")
      .isNotDisabled("composer submit button re-enables live");

    // Stale-client server rejection surfaces specific slow mode error in dialog
    postCreateError =
      "Only members of trust_level_2 can reply while slow mode is on.";
    await click("#reply-control .create");

    assert
      .dom(".dialog-body")
      .includesText(
        postCreateError,
        "surfaces specific server slow mode error in dialog"
      );
    assert
      .dom("#reply-control.open")
      .exists("keeps composer open with draft intact after rejection");
  });
});
