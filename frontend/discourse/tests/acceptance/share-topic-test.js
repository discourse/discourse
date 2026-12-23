import { set } from "@ember/object";
import { getOwner } from "@ember/owner";
import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import CategoryFixtures from "discourse/tests/fixtures/category-fixtures";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Share and Invite modal", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get(`/c/2481/visible_groups.json`, () =>
      helper.response(200, {
        groups: ["group_name_1", "group_name_2"],
      })
    );

    server.get("/posts/by_number/280/1", () =>
      helper.response({ id: 398, post_number: 1, topic_id: 280 })
    );

    server.get(`/c/2/visible_groups.json`, () =>
      helper.response(200, {
        groups: [],
      })
    );
  });

  test("Topic footer button", async function (assert) {
    await visit("/t/internationalization-localization/280");

    assert
      .dom("#topic-footer-button-share-and-invite")
      .exists("the button exists");

    assert
      .dom(
        "#topic-footer-button-share-and-invite svg.d-icon-d-topic-share use[href='#arrow-up-from-bracket']"
      )
      .exists("the button uses the share icon");

    await click("#topic-footer-button-share-and-invite");

    assert.dom(".share-topic-modal").exists("shows the modal");

    assert
      .dom("#modal-alert.alert-warning")
      .doesNotExist("it does not show the alert with restricted groups");

    assert
      .dom("input.invite-link")
      .includesValue(
        "/t/internationalization-localization/280?u=eviltrout",
        "shows the topic sharing url"
      );

    assert
      .dom(".link-share-actions .invite")
      .exists("it shows the invite button");

    await click(".link-share-actions .invite");

    assert.dom(".create-invite-modal").exists();
  });

  test("New topic button on mega topics", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-button-share-and-invite");

    const { postStream } = getOwner(this).lookup("controller:topic").model;
    postStream.isMegaTopic = true;
    postStream.posts.shift();

    await click(".share-topic-modal .new-topic");

    assert.dom("#reply-control .d-editor-input").exists();
  });

  test("Post date link", async function (assert) {
    await visit("/t/short-topic-with-two-posts/54077");
    assert
      .dom("#post_2 .post-info.post-date a")
      .hasAttribute(
        "href",
        "/t/short-topic-with-two-posts/54077/2?u=eviltrout"
      );

    await click("#post_2 a.post-date");
    assert.dom(".share-topic-modal").exists("shows the share modal");
    assert.strictEqual(
      currentURL(),
      "/t/short-topic-with-two-posts/54077",
      "it does not route to post #2"
    );
  });

  test("Share topic in a restricted category", async function (assert) {
    await visit("/t/topic-in-restricted-group/2481");

    assert
      .dom("#topic-footer-button-share-and-invite")
      .exists("the button exists");

    await click("#topic-footer-button-share-and-invite");

    assert.dom(".share-topic-modal").exists("shows the modal");
    assert
      .dom("#modal-alert.alert-warning")
      .exists("it shows restricted warning");
    assert.dom("#modal-alert.alert-warning").hasText(
      i18n("topic.share.restricted_groups", {
        count: 2,
        groupNames: "group_name_1, group_name_2",
      }),
      "it shows correct restricted group name"
    );
  });
});

acceptance("Share and Invite modal - mobile", function (needs) {
  needs.user();
  needs.mobileView();

  test("Topic footer mobile button", async function (assert) {
    await visit("/t/internationalization-localization/280");

    await click(".topic-footer-button.share-and-invite");

    assert.dom(".share-topic-modal").exists("shows the modal");
  });
});

acceptance("Share url with badges disabled - desktop", function (needs) {
  needs.user();
  needs.settings({ enable_badges: false });

  needs.pretender((server, helper) => {
    server.get("/c/feature/find_by_slug.json", () =>
      helper.response(200, CategoryFixtures["/c/1/show.json"])
    );
  });

  test("topic footer button - badges disabled - desktop", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-button-share-and-invite");

    assert
      .dom("input.invite-link")
      .doesNotIncludeValue(
        "?u=eviltrout",
        "doesn't add the username param when badges are disabled"
      );
  });
});

acceptance("With username in share links disabled - desktop", function (needs) {
  needs.user();
  needs.settings({ allow_username_in_share_links: false });

  needs.pretender((server, helper) => {
    server.get("/c/feature/find_by_slug.json", () =>
      helper.response(200, CategoryFixtures["/c/1/show.json"])
    );
  });

  test("topic footer button - username in share links disabled - desktop", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-button-share-and-invite");

    assert
      .dom("input.invite-link")
      .doesNotIncludeValue(
        "?u=eviltrout",
        "doesn't add the username param when username in share links are disabled"
      );
  });
});

acceptance("Share and Invite modal - private contexts", function (needs) {
  needs.user();

  needs.settings({ login_required: false });

  needs.pretender((server, helper) => {
    server.get("/posts/by_number/280/1", () =>
      helper.response({ id: 398, post_number: 1, topic_id: 280 })
    );

    server.get(`/c/2/visible_groups.json`, () =>
      helper.response(200, {
        groups: [],
      })
    );
  });

  async function openShareModalForPrivateContext(assert, makePrivate) {
    await visit("/t/internationalization-localization/280");
    const topic = getOwner(this).lookup("controller:topic").model;
    makePrivate(topic);

    await click("#topic-footer-button-share-and-invite");

    assert.dom(".share-topic-modal").exists("shows the modal");
    assert
      .dom(".share-topic-modal .share-twitter")
      .exists("social share links are still shown");
    assert
      .dom(".share-topic-modal .share-twitter")
      .hasClass("disabled", "social share links are visually disabled");
    assert
      .dom(".share-topic-modal .share-twitter")
      .doesNotHaveAttribute(
        "disabled",
        "native disabled is avoided so the tooltip can show on hover"
      );
    assert
      .dom(".share-topic-modal .share-twitter")
      .hasAttribute("aria-disabled", "true");
    assert
      .dom(".share-topic-modal .share-twitter")
      .hasAttribute(
        "title",
        i18n("share.private_context"),
        "tooltip explains why sharing is unavailable"
      );

    assert
      .dom(".share-topic-modal .share-email")
      .doesNotHaveClass("disabled", "email can still be used");
    assert
      .dom(".share-topic-modal .share-email")
      .hasAttribute("title", i18n("share.email"));
  }

  test("share sources are disabled in a private message", async function (assert) {
    await openShareModalForPrivateContext.call(this, assert, (topic) => {
      // The header PM participants row reads these; the fixture omits them.
      set(topic, "details", {
        ...topic.details,
        allowed_users: [],
        allowed_groups: [],
      });
      set(topic, "archetype", "private_message");
    });
  });

  test("share sources are disabled on a hidden topic", async function (assert) {
    await openShareModalForPrivateContext.call(this, assert, (topic) =>
      set(topic, "visible", false)
    );
  });

  test("share sources are disabled in a private category", async function (assert) {
    await openShareModalForPrivateContext.call(
      this,
      assert,
      (topic) => set(topic, "category_id", 24) // "Shared Drafts", read_restricted in fixtures
    );
  });

  test("share sources are hidden when login is required", async function (assert) {
    this.siteSettings.login_required = true;
    await visit("/t/internationalization-localization/280");

    await click("#topic-footer-button-share-and-invite");

    assert
      .dom(".share-topic-modal .share-twitter")
      .doesNotExist("social share links are hidden on login required sites");
    assert
      .dom(".share-topic-modal .share-email")
      .exists("email is still available");
  });
});
