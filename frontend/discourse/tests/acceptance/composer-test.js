import {
  click,
  currentURL,
  fillIn,
  find,
  focus,
  resetOnerror,
  settled,
  setupOnerror,
  triggerEvent,
  triggerKeyEvent,
  visit,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import LinkLookup from "discourse/lib/link-lookup";
import { cloneJSON } from "discourse/lib/object";
import { headerOffset } from "discourse/lib/offset-calculator";
import { withPluginApi } from "discourse/lib/plugin-api";
import { formatShortcut } from "discourse/lib/shortcut-format";
import Composer, { CREATE_TOPIC } from "discourse/models/composer";
import Draft from "discourse/models/draft";
import { capabilities } from "discourse/services/capabilities";
import TopicFixtures from "discourse/tests/fixtures/topic";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  metaModifier,
  paste,
  selectText,
  settledAfterFrame,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import {
  dragPointer,
  stubPointerCapture,
} from "discourse/tests/helpers/ui-kit/pointer-gesture-helper";
import { i18n } from "discourse-i18n";

function composerResizeMeasurements() {
  const replyControl = find("#reply-control");
  const currentHeight = replyControl.offsetHeight;
  const minimumHeight = parseInt(getComputedStyle(replyControl).minHeight, 10);
  const maximumHeight = window.innerHeight - headerOffset();
  const targetHeight = Math.floor(
    minimumHeight + (maximumHeight - minimumHeight) / 2
  );

  return {
    currentHeight,
    minimumHeight,
    maximumHeight,
    targetHeight,
  };
}

function dragCoordinatesForHeight(currentHeight, targetHeight) {
  const from = 500;

  return { from, to: from + currentHeight - targetHeight };
}

acceptance(`Composer`, function (needs) {
  needs.user({
    id: 5,
    username: "kris",
    whisperer: true,
  });
  needs.settings({
    general_category_id: 1,
    default_composer_category: 1,
  });
  needs.site({
    can_tag_topics: true,
    categories: [
      {
        id: 1,
        name: "General",
        slug: "general",
        permission: 1,
        topic_template: null,
      },
      {
        id: 2,
        name: "test too",
        slug: "test-too",
        permission: 1,
        topic_template: "",
      },
    ],
  });
  needs.pretender((server, helper) => {
    server.put("/u/kris.json", () => helper.response({ user: {} }));
    server.post("/uploads/lookup-urls", () => {
      return helper.response([]);
    });
    server.get("/posts/419", () => {
      return helper.response({ id: 419 });
    });
    server.get("/composer/mentions", () => {
      return helper.response({
        users: [],
        user_reasons: {},
        groups: { staff: { user_count: 30 } },
        group_reasons: {},
        max_users_notified_per_group_mention: 100,
      });
    });
    server.get("/t/960.json", () => {
      const topicList = cloneJSON(TopicFixtures["/t/9/1.json"]);
      topicList.post_stream.posts[2].post_type = 4;
      return helper.response(topicList);
    });
  });

  test("Composer is opened", async function (assert) {
    await visit("/");
    await click("#create-topic");
    // Check that the default category is selected
    assert.strictEqual(selectKit(".category-chooser").header().value(), "1");

    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      "var(--new-topic-composer-height, 400px)",
      "sets --composer-height to 400px when creating topic"
    );

    await click(".toggle-minimize");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      "40px",
      "sets --composer-height to 40px when composer is minimized without content"
    );

    await click("#reply-control");
    await fillIn(
      ".d-editor-input",
      "this is the *content* of a new topic post"
    );
    await click(".toggle-minimize");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      "40px",
      "sets --composer-height to 40px when composer is minimized to draft mode"
    );

    await click("#reply-control");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      "var(--new-topic-composer-height, 400px)",
      "sets --composer-height back to 400px when composer is opened from draft mode"
    );

    await fillIn(".d-editor-input", "");
    await click("#reply-control .discard-button");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      "",
      "removes --composer-height property when composer is closed"
    );
  });

  test("persists and restores a dragged height", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const { currentHeight, minimumHeight, maximumHeight, targetHeight } =
      composerResizeMeasurements();
    const expectedHeight = `${targetHeight}px`;

    assert.true(
      targetHeight > minimumHeight,
      "selects a target above the measured minimum clamp"
    );
    assert.true(
      targetHeight < maximumHeight,
      "selects a target below the measured maximum clamp"
    );

    await dragPointer(
      ".grippie",
      dragCoordinatesForHeight(currentHeight, targetHeight)
    );

    assert.strictEqual(
      localStorage.getItem("__test_discourse_composerHeight"),
      expectedHeight,
      "persists the specific measured mid-range height"
    );

    await visit("/"); // reload page
    await click("#create-topic");

    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      expectedHeight,
      "restores that specific height on a later visit"
    );
  });

  test("restores the dragged height when resuming a minimized draft", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn(".d-editor-input", "this draft has been resized");

    const { currentHeight, minimumHeight, maximumHeight, targetHeight } =
      composerResizeMeasurements();
    const resizedHeight = `${targetHeight}px`;

    assert.true(
      targetHeight > minimumHeight,
      "selects a target above the measured minimum clamp"
    );
    assert.true(
      targetHeight < maximumHeight,
      "selects a target below the measured maximum clamp"
    );

    await dragPointer(
      ".grippie",
      dragCoordinatesForHeight(currentHeight, targetHeight)
    );
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      resizedHeight,
      "first applies a height that is neither the default nor the minimum"
    );

    await dragPointer(".grippie", { from: 500, to: 500 });
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      resizedHeight,
      "starts a later resize from the current live composer height"
    );

    await click(".toggle-minimize");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      "40px",
      "minimizes to the draft bar"
    );

    await click("#reply-control");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      resizedHeight,
      "restores the resized height instead of the default when resumed"
    );
  });

  test("the grippie is an operable separator", async function (assert) {
    await visit("/");
    await click("#create-topic");

    // The announced height follows a ResizeObserver, which `settled()` doesn't wait for.
    await waitUntil(
      () =>
        find(".grippie").getAttribute("aria-valuenow") ===
        `${find("#reply-control").offsetHeight}`
    );

    const { currentHeight, minimumHeight, maximumHeight } =
      composerResizeMeasurements();

    assert
      .dom(".grippie")
      .hasAttribute("role", "separator", "identifies the resize separator")
      .hasAttribute(
        "aria-orientation",
        "horizontal",
        "describes the separator's visual orientation"
      )
      .hasAttribute("aria-label", i18n("composer.resize"), "labels the grippie")
      .hasAttribute("tabindex", "0", "makes the grippie keyboard focusable")
      .hasAttribute(
        "aria-valuenow",
        `${currentHeight}`,
        "exposes the current composer height"
      )
      .hasAttribute(
        "aria-valuemin",
        `${minimumHeight}`,
        "exposes the computed minimum height"
      )
      .hasAttribute(
        "aria-valuemax",
        `${maximumHeight}`,
        "exposes the current viewport maximum"
      );

    // Held throughout, so all three keys are one gesture. What a release commits
    // is covered by the ComposerContainer rendering tests, which is also where it
    // belongs: a release inside the composer schedules an unrelated
    // similar-topics lookup that has nothing to do with resizing.
    await triggerKeyEvent(".grippie", "keydown", "Home");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      `${minimumHeight}px`,
      "Home resizes to the computed minimum"
    );

    await triggerKeyEvent(".grippie", "keydown", "ArrowUp");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      `${minimumHeight + 16}px`,
      "ArrowUp grows the composer away from the minimum clamp"
    );

    await triggerKeyEvent(".grippie", "keydown", "End");
    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      `${maximumHeight}px`,
      "End resizes to the current viewport maximum"
    );
  });

  test("a pointer resize fires each lifecycle event once", async function (assert) {
    await visit("/");
    await click("#create-topic");

    const appEvents = this.container.lookup("service:app-events");
    appEvents.on("composer:resize-started", () => assert.step("started"));
    appEvents.on("composer:resize-ended", () => assert.step("ended"));

    const { currentHeight, targetHeight } = composerResizeMeasurements();
    await dragPointer(
      ".grippie",
      dragCoordinatesForHeight(currentHeight, targetHeight)
    );

    assert.verifySteps(
      ["started", "ended"],
      "fires each resize lifecycle event exactly once"
    );
  });

  test("a click on the grippie opens no resize", async function (assert) {
    await visit("/");
    await click("#create-topic");

    const appEvents = this.container.lookup("service:app-events");
    appEvents.on("composer:resize-started", () => assert.step("started"));
    appEvents.on("composer:resize-ended", () => assert.step("ended"));

    const grippie = find(".grippie");
    stubPointerCapture(grippie);
    await triggerEvent(grippie, "pointerdown", {
      button: 0,
      clientY: 400,
      pointerId: 1,
    });
    await triggerEvent(grippie, "pointerup", {
      button: 0,
      clientY: 400,
      pointerId: 1,
    });

    // A started without an ended strands every subscriber that undoes something
    // on the end. Chat suppresses the drawer's transitions for the length of a
    // composer resize and only restores them on the end, so an unclosed gesture
    // leaves them suppressed for the rest of the session.
    assert.verifySteps(
      [],
      "a press that never resized opens no gesture, so nothing is left waiting to be closed"
    );
  });

  test("a failed persistence write still ends the resize", async function (assert) {
    await visit("/");
    await click("#create-topic");

    const appEvents = this.container.lookup("service:app-events");
    appEvents.on("composer:resize-ended", () => assert.step("ended"));

    const keyValueStore = this.container.lookup("service:key-value-store");
    const setStub = sinon
      .stub(keyValueStore, "set")
      .throws(new Error("simulated localStorage quota failure"));

    const { currentHeight, targetHeight } = composerResizeMeasurements();
    setupOnerror((error) => {
      if (error.message !== "simulated localStorage quota failure") {
        throw error;
      }
    });
    try {
      await dragPointer(
        ".grippie",
        dragCoordinatesForHeight(currentHeight, targetHeight)
      );
    } finally {
      resetOnerror();
    }

    assert.true(
      setStub.calledOnce,
      "the resize attempts the persistence write"
    );
    assert.verifySteps(
      ["ended"],
      "composer:resize-ended fires after a failed persistence write"
    );
  });

  test("a window resize refreshes the announced maximum", async function (assert) {
    const initialWindowHeight = 900;
    const expandedWindowHeight = 1200;
    const innerHeightStub = sinon
      .stub(window, "innerHeight")
      .value(initialWindowHeight);

    await visit("/");
    const replyControl = find("#reply-control");
    replyControl.style.transition = "none";
    replyControl.style.maxHeight = "none";
    await click("#create-topic");

    const initialComposerHeight = replyControl.offsetHeight;
    const headerHeight = headerOffset();

    innerHeightStub.value(expandedWindowHeight);
    window.dispatchEvent(new Event("resize"));
    await settled();

    assert.strictEqual(
      replyControl.offsetHeight,
      initialComposerHeight,
      "the window resize leaves the fixed-height composer unchanged"
    );
    assert
      .dom(".grippie")
      .hasAttribute(
        "aria-valuemax",
        `${expandedWindowHeight - headerHeight}`,
        "a window resize publishes the composer's new maximum height"
      );
  });

  test("persists once, when the resize ends", async function (assert) {
    await visit("/");
    await click("#create-topic");

    const keyValueStore = this.container.lookup("service:key-value-store");
    const setSpy = sinon.spy(keyValueStore, "set");
    const { currentHeight, minimumHeight, maximumHeight, targetHeight } =
      composerResizeMeasurements();
    const expectedHeight = `${targetHeight}px`;
    const { from, to } = dragCoordinatesForHeight(currentHeight, targetHeight);
    const grippie = find(".grippie");
    stubPointerCapture(grippie);

    assert.true(
      targetHeight > minimumHeight,
      "selects a target above the measured minimum clamp"
    );
    assert.true(
      targetHeight < maximumHeight,
      "selects a target below the measured maximum clamp"
    );

    await triggerEvent(grippie, "pointerdown", {
      button: 0,
      clientY: from,
      pointerId: 1,
    });
    await triggerEvent(grippie, "pointermove", {
      button: 0,
      clientY: to,
      pointerId: 1,
    });
    await settledAfterFrame();

    assert.strictEqual(
      document.documentElement.style.getPropertyValue("--composer-height"),
      expectedHeight,
      "applies the resized height on the animation-frame move"
    );
    assert.strictEqual(
      setSpy.callCount,
      0,
      "does not persist during the animation-frame move"
    );

    await triggerEvent(grippie, "pointerup", {
      button: 0,
      clientY: to,
      pointerId: 1,
    });

    assert.strictEqual(setSpy.callCount, 1, "persists once when resizing ends");
    assert.deepEqual(
      setSpy.firstCall?.args,
      [{ key: "composerHeight", value: expectedHeight }],
      "persists the final height"
    );
  });

  test("clears transitions from the first move to the end", async function (assert) {
    await visit("/");
    await click("#create-topic");

    const replyControl = find("#reply-control");
    const { currentHeight, targetHeight } = composerResizeMeasurements();
    const { from, to } = dragCoordinatesForHeight(currentHeight, targetHeight);
    const grippie = find(".grippie");
    stubPointerCapture(grippie);

    await triggerEvent(grippie, "pointerdown", {
      button: 0,
      clientY: from,
      pointerId: 1,
    });
    assert
      .dom(replyControl)
      .doesNotHaveClass("clear-transitions", "keeps transitions on at press");

    await triggerEvent(grippie, "pointermove", {
      button: 0,
      clientY: to,
      pointerId: 1,
    });
    await settledAfterFrame();
    assert
      .dom(replyControl)
      .hasClass("clear-transitions", "clears transitions on the first move");

    await triggerEvent(grippie, "pointerup", {
      button: 0,
      clientY: to,
      pointerId: 1,
    });
    assert
      .dom(replyControl)
      .doesNotHaveClass(
        "clear-transitions",
        "restores transitions at resize end"
      );
  });

  test("fires resize event after width transition", async function (assert) {
    await visit("/");
    await click("#create-topic");

    const appEvents = this.container.lookup("service:app-events");
    let resizedTriggered = false;
    appEvents.on("composer:resized", () => (resizedTriggered = true));

    await triggerEvent("#reply-control", "transitionend", {
      propertyName: "max-width",
    });

    assert.true(resizedTriggered, "composer:resized is triggered");
  });

  test("composer controls", async function (assert) {
    await visit("/");
    assert.dom("#create-topic").exists("the create button is visible");

    await click("#create-topic");
    assert.dom(".d-editor-input").exists("the composer input is visible");
    await focus(".title-input input");
    assert
      .dom(".title-input .popup-tip.good.hide")
      .exists("title errors are hidden by default");
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.bad.hide")
      .exists("body errors are hidden by default");

    await click(".toggle-preview");
    assert
      .dom(".d-editor-preview")
      .isNotVisible("clicking the toggle hides the preview");

    await click(".toggle-preview");
    assert
      .dom(".d-editor-preview")
      .isVisible("clicking the toggle shows the preview again");

    await click("#reply-control button.create");
    assert
      .dom(".title-input .popup-tip.bad")
      .exists("shows the empty title error");
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.bad")
      .exists("shows the empty body error");

    await fillIn("#reply-title", "this is my new topic title");
    assert
      .dom(".title-input .popup-tip.good.hide")
      .exists("the title is now good");

    await triggerKeyEvent(
      ".d-editor-textarea-wrapper .popup-tip.bad",
      "keydown",
      "Enter"
    );
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.bad.hide")
      .exists("body error is dismissed via keyboard");

    await fillIn(".d-editor-input", "this is the *content* of a post");
    assert
      .dom(".d-editor-preview")
      .hasHtml(
        "<p>this is the <em>content</em> of a post</p>",
        "previews content"
      );
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.good")
      .exists("the body is now good");

    const textarea = find("#reply-control .d-editor-input");
    textarea.selectionStart = textarea.value.length;
    textarea.selectionEnd = textarea.value.length;

    await triggerKeyEvent(textarea, "keydown", "B", metaModifier);

    assert
      .dom("#reply-control .d-editor-input")
      .hasValue(
        `this is the *content* of a post**${i18n("composer.bold_text")}**`,
        "supports keyboard shortcuts"
      );

    await click("#reply-control .discard-button");
    assert.dom(".d-modal").exists("pops up a confirmation dialog");

    await click(".d-modal__footer .discard-draft-modal__discard-btn");
    assert
      .dom(".d-modal__body")
      .doesNotExist("the confirmation can be cancelled");
  });

  test("Create a topic with server side errors", async function (assert) {
    pretender.post("/posts", function () {
      return response(422, {
        errors: ["That title has already been taken"],
      });
    });

    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "this title triggers an error");
    await fillIn(".d-editor-input", "this is the *content* of a post");
    await click("#reply-control button.create");
    assert.dom(".dialog-body").exists("pops up an error message");

    await click(".dialog-footer .btn-primary");
    assert.dom(".dialog-body").doesNotExist("dismisses the error");
    assert.dom(".d-editor-input").exists("the composer input is visible");
  });

  test("Create a Topic", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "Internationalization Localization");
    await fillIn(
      ".d-editor-input",
      "this is the *content* of a new topic post"
    );
    await click("#reply-control button.create");
    assert.strictEqual(
      currentURL(),
      "/t/internationalization-localization/280",
      "transitions to the newly created topic URL"
    );
  });

  test("Create an enqueued Topic", async function (assert) {
    pretender.post("/posts", function () {
      return response(200, {
        success: true,
        action: "enqueued",
        pending_post: {
          id: 1234,
          raw: "enqueue this content please",
        },
      });
    });

    let draftDeleteBody;
    pretender.delete("/drafts/:key", function (request) {
      draftDeleteBody = request.requestBody;
      return response({ success: "OK" });
    });

    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "Internationalization Localization");
    await fillIn(".d-editor-input", "enqueue this content please");
    await click("#reply-control button.create");
    assert.dom(".d-modal").exists("pops up a modal");
    assert.strictEqual(currentURL(), "/", "doesn't change routes");

    await click(".d-modal__footer button");
    assert.dom(".d-modal").doesNotExist("the modal can be dismissed");
    assert
      .dom("#reply-control")
      .hasClass("closed", "composer is closed after enqueuing");
    assert
      .dom(".saving-text")
      .doesNotExist("composer is not stuck in saving state");
    assert.true(
      draftDeleteBody?.includes("permanent=true"),
      "deletes the draft outright since its content was submitted"
    );
  });

  test("Can display a message and route to a URL", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "This title doesn't matter");
    await fillIn(".d-editor-input", "custom message that is a good length");
    await click("#reply-control button.create");

    assert
      .dom("#dialog-holder .dialog-body")
      .hasText("This is a custom response");
    assert.strictEqual(currentURL(), "/", "doesn't change routes");

    await click(".dialog-footer .btn-primary");
    assert.strictEqual(
      currentURL(),
      "/faq",
      "can navigate to a `route_to` destination"
    );
  });

  test("Create a Reply", async function (assert) {
    await visit("/t/internationalization-localization/280");

    assert
      .dom('article[data-post-id="12345"]')
      .doesNotExist("the post is not in the DOM");

    await click("#topic-footer-buttons .btn.create");
    assert.dom(".d-editor-input").exists("the composer input is visible");
    assert
      .dom("#reply-title")
      .doesNotExist("there is no title since this is a reply");

    await fillIn(".d-editor-input", "this is the content of my reply");
    await click("#reply-control button.create");
    assert
      .dom(".topic-post:nth-last-child(1 of .topic-post) .cooked p")
      .hasText("this is the content of my reply");
  });

  test("Replying to the first post in a topic is a topic reply", async function (assert) {
    await visit("/t/internationalization-localization/280");

    await click("#post_1 .reply.create");
    assert
      .dom(".composer-actions-trigger")
      .includesText(i18n("composer.composer_actions.reply_to_topic.trigger"));

    await click("#post_1 .reply.create");
    assert
      .dom(".composer-actions-trigger")
      .includesText(i18n("composer.composer_actions.reply_to_topic.trigger"));
  });

  test("Can edit a post after starting a reply", async function (assert) {
    await visit("/t/internationalization-localization/280");

    await click("#topic-footer-buttons .create");
    await fillIn(".d-editor-input", "this is the content of my reply");

    await click(".topic-post[data-post-number='1'] button.show-more-actions");
    await click(".topic-post[data-post-number='1'] button.edit");

    await click(".d-modal__footer .discard-draft-modal__cancel-btn");
    assert.dom(".discard-draft-modal.d-modal").doesNotExist();
    assert
      .dom(".d-editor-input")
      .hasValue(
        "this is the content of my reply",
        "composer does not switch on dismissed Discard draft confirmation modal"
      );

    await click(".topic-post[data-post-number='1'] button.edit");
    await click(".d-modal__footer .discard-draft-modal__discard-btn");
    assert.dom(".discard-draft-modal.d-modal").doesNotExist();

    assert
      .dom(".d-editor-input")
      .hasValue(
        find(".topic-post[data-post-number='1'] .cooked > p").innerText,
        "composer has contents of post to be edited"
      );
  });

  test("Can dismiss Discard draft confirmation modal when replying on a different topic", async function (assert) {
    await visit("/t/internationalization-localization/280");

    await click("#topic-footer-buttons .create");
    await fillIn(".d-editor-input", "this is the content of my reply");

    await visit("/t/this-is-a-test-topic/9");
    await click("#topic-footer-buttons .create");
    assert.dom(".discard-draft-modal.d-modal").exists();

    await click(".d-modal__footer .discard-draft-modal__cancel-btn");
    assert.dom(".discard-draft-modal.d-modal").doesNotExist();

    assert
      .dom(".d-editor-input")
      .hasValue(
        "this is the content of my reply",
        "composer does not switch on dismissed Discard draft confirmation modal"
      );
  });

  test("Posting on a different topic", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .btn.create");
    await fillIn(
      ".d-editor-input",
      "this is the content for a different topic"
    );
    await visit("/t/1-3-0beta9-no-rate-limit-popups/28830");

    assert.strictEqual(
      currentURL(),
      "/t/1-3-0beta9-no-rate-limit-popups/28830"
    );

    await click("#reply-control button.create");

    assert.dom(".reply-where-modal").exists("pops up a modal");
    assert
      .dom(".topic-title")
      .exists({ count: 2 }, "it renders the two topics");
    assert
      .dom(".btn-reply-where:nth-of-type(1) .badge-category__name")
      .hasText("test too", "it renders the category name");
    assert
      .dom(".btn-reply-where:nth-of-type(2) .discourse-tags")
      .hasText("foo", "it renders the tags");

    await click(".btn-reply-here");

    assert
      .dom(".topic-post:nth-last-child(1 of .topic-post) .cooked p")
      .hasText(
        "If you use gettext format you could leverage Launchpad translations and the community behind it."
      );
  });

  test("Discard draft modal works when switching topics", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .btn.create");
    await fillIn(".d-editor-input", "this is the content of the first reply");

    await visit("/t/this-is-a-test-topic/9");
    assert.true(
      currentURL().startsWith("/t/this-is-a-test-topic/9"),
      "moves to second topic"
    );
    await click("#topic-footer-buttons .btn.create");
    assert
      .dom(".discard-draft-modal.d-modal")
      .exists("pops up the discard drafts modal");

    await click(".d-modal__footer .discard-draft-modal__cancel-btn");

    assert.dom(".discard-draft-modal.d-modal").doesNotExist("hides modal");
    await click("#topic-footer-buttons .btn.create");
    assert
      .dom(".discard-draft-modal.d-modal")
      .exists("pops up the modal again");

    await click(".d-modal__footer .discard-draft-modal__discard-btn");

    assert
      .dom(".d-editor-input")
      .hasValue(
        "This is a draft of the first post",
        "loads the existing draft"
      );
  });

  test("Loads draft in composer when clicking reply on a topic with existing draft", async function (assert) {
    await visit("/t/internationalization-localization/280");

    await click("#topic-footer-buttons .btn.create");

    assert.dom(".d-editor-input").hasValue("This is a draft of the first post");
  });

  test("Autosaves drafts after cancelling Discard draft confirmation modal", async function (assert) {
    pretender.post("/drafts.json", function () {
      assert.step("saveDraft");
      return response(200, {});
    });
    pretender.get("/drafts/topic_280.json", function () {
      return response(200, { draft: null });
    });

    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .btn.create");
    await fillIn(".d-editor-input", "this is draft content of the reply");
    assert.verifySteps(["saveDraft"], "first draft is auto saved");

    await click("#reply-control .discard-button");
    assert
      .dom(".discard-draft-modal.d-modal")
      .exists("shows Discard draft confirmation modal");

    await click(".d-modal__footer .discard-draft-modal__cancel-btn");
    assert
      .dom(".discard-draft-modal.d-modal")
      .doesNotExist("hides modal on Cancel button click");
    assert
      .dom(".d-editor-input")
      .hasValue(
        "this is draft content of the reply",
        "composer has the content of the first draft"
      );

    await fillIn(
      ".d-editor-input",
      "this is the first update to the draft content",
      "update content in the composer"
    );
    assert.verifySteps(["saveDraft"], "second draft is saved");

    await click("#reply-control .discard-button");
    assert
      .dom(".discard-draft-modal.d-modal")
      .exists("pops up the discard drafts modal");

    await triggerKeyEvent(".discard-draft-modal", "keydown", "Escape");
    assert
      .dom(".discard-draft-modal.d-modal")
      .doesNotExist("hides modal on Esc key stroke");

    await fillIn(
      ".d-editor-input",
      "this is the second update to the draft content",
      "update content in the composer"
    );
    assert.verifySteps(["saveDraft"], "third draft is saved");

    await click("#reply-control button.create");
    assert
      .dom(".topic-post:nth-last-child(1 of .topic-post) .cooked p")
      .hasText("this is the second update to the draft content");
  });

  test("Create an enqueued Reply", async function (assert) {
    pretender.post("/posts", function () {
      return response(200, {
        success: true,
        action: "enqueued",
        pending_post: {
          id: 1234,
          raw: "enqueue this content please",
        },
      });
    });

    await visit("/t/internationalization-localization/280");
    assert.dom(".pending-posts .reviewable-item").doesNotExist();

    await click("#topic-footer-buttons .btn.create");
    assert.dom(".d-editor-input").exists("the composer input is visible");
    assert
      .dom("#reply-title")
      .doesNotExist("there is no title since this is a reply");

    await fillIn(".d-editor-input", "enqueue this content please");
    await click("#reply-control button.create");
    assert
      .dom(".topic-post:nth-last-child(1 of .topic-post) .cooked p")
      .doesNotIncludeText(
        "enqueue this content please",
        "doesn't insert the post"
      );
    assert.dom(".d-modal").exists("pops up a modal");

    await click(".d-modal__footer button");
    assert.dom(".d-modal").doesNotExist("the modal can be dismissed");
    assert.dom(".pending-posts .reviewable-item").exists();
    assert
      .dom("#reply-control")
      .hasClass("closed", "composer is closed after enqueuing");
    assert
      .dom(".saving-text")
      .doesNotExist("composer is not stuck in saving state");
  });

  test("shows a failed draft deletion when the composer reopens", async function (assert) {
    pretender.post("/posts", () =>
      response({ success: true, action: "enqueued" })
    );
    pretender.delete("/drafts/:draft_key", () =>
      response(500, { errors: ["The draft could not be deleted"] })
    );

    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .btn.create");
    await fillIn(".d-editor-input", "enqueue this content please");
    await click("#reply-control button.create");
    await click(".d-modal__footer button");
    await this.container.lookup("service:composer").close();
    await click("#topic-footer-buttons .btn.create");

    assert
      .dom(".dialog-body")
      .includesText("The draft could not be deleted", "the error is shown");
  });

  test("Edit the first post", async function (assert) {
    await visit("/t/internationalization-localization/280");

    assert
      .dom(".topic-post[data-post-number='1'] .post-info.edits")
      .doesNotExist("has no edits icon at first");

    await click(".topic-post[data-post-number='1'] button.show-more-actions");
    await click(".topic-post[data-post-number='1'] button.edit");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^Any plans to support/,
        "populates the input with the post text"
      );

    await fillIn(".d-editor-input", "This is the new text for the post");
    await fillIn("#reply-title", "This is the new text for the title");
    await click("#reply-control button.create");
    assert.dom(".d-editor-input").doesNotExist("closes the composer");
    assert
      .dom(".topic-post[data-post-number='1'] .post-info.edits")
      .exists("has the edits icon");
    assert
      .dom("#topic-title h1")
      .includesText(
        "This is the new text for the title",
        "shows the new title"
      );
    assert
      .dom(".topic-post[data-post-number='1'] .cooked")
      .includesText("This is the new text for the post", "updates the post");
  });

  test("Editing a post stages new content", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click(".topic-post button.show-more-actions");
    await click(".topic-post button.edit");

    await fillIn(".d-editor-input", "will return empty json");
    await fillIn("#reply-title", "This is the new text for the title");

    const done = assert.async();

    pretender.put("/posts/:post_id", async () => {
      // at this point, request is in flight, so post is staged
      await waitFor(".topic-post.staged");

      assert.dom(".topic-post.staged").exists();
      assert
        .dom(".topic-post.staged .cooked")
        .hasText("will return empty json");

      done();

      return response(200, {});
    });

    await click("#reply-control button.create");

    await visit("/t/internationalization-localization/280");
    assert.dom(".topic-post.staged").doesNotExist();
  });

  test("Composer can switch between edits", async function (assert) {
    await visit("/t/this-is-a-test-topic/9");

    await click(".topic-post[data-post-number='1'] button.edit");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^This is the first post\./,
        "populates the input with the post text"
      );
    await click(".topic-post[data-post-number='2'] button.edit");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^This is the second post\./,
        "populates the input with the post text"
      );
  });

  test("Composer with dirty edit can toggle to another edit", async function (assert) {
    await visit("/t/this-is-a-test-topic/9");

    await click(".topic-post[data-post-number='1'] button.edit");
    await fillIn(".d-editor-input", "This is a dirty reply");
    await click(".topic-post[data-post-number='2'] button.edit");
    assert
      .dom(".discard-draft-modal.d-modal")
      .exists("pops up a confirmation dialog");

    await click(".d-modal__footer .discard-draft-modal__discard-btn");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^This is the second post\./,
        "populates the input with the post text"
      );
  });

  test("Composer can toggle between edit and reply on the OP", async function (assert) {
    await visit("/t/this-is-a-test-topic/54081");

    await click(".topic-post[data-post-number='1'] button.edit");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^This is the first post\./,
        "populates the input with the post text"
      );

    await click(".topic-post[data-post-number='1'] button.reply");
    assert.dom(".d-editor-input").hasNoValue("clears the composer input");

    await click(".topic-post[data-post-number='1'] button.edit");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^This is the first post\./,
        "populates the input with the post text"
      );
  });

  test("Composer can toggle between edit and reply on a reply", async function (assert) {
    await visit("/t/this-is-a-test-topic/54081");

    await click(".topic-post[data-post-number='2'] button.edit");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^This is the second post\./,
        "populates the input with the post text"
      );

    await click(".topic-post[data-post-number='2'] button.reply");
    assert.dom(".d-editor-input").hasNoValue("clears the composer input");

    await click(".topic-post[data-post-number='2'] button.edit");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^This is the second post\./,
        "populates the input with the post text"
      );
  });

  test("Composer can toggle whispers when whisperer user", async function (assert) {
    await visit("/t/this-is-a-test-topic/9");
    await click(".topic-post[data-post-number='1'] button.reply");

    await click(".composer-actions-trigger");

    assert
      .dom(".composer-toggle-whisper")
      .exists("whisper toggle item is visible in dropdown");

    await click(".composer-toggle-whisper .d-toggle-switch__checkbox");

    assert
      .dom(
        ".composer-toggle-whisper .d-toggle-switch__checkbox[aria-checked='true']"
      )
      .exists("sets the post type to whisper");

    await click(".composer-toggle-whisper .d-toggle-switch__checkbox");

    assert
      .dom(
        ".composer-toggle-whisper .d-toggle-switch__checkbox[aria-checked='false']"
      )
      .exists("removes the whisper mode");
  });

  test("Composer can toggle layouts (open, fullscreen and draft)", async function (assert) {
    await visit("/t/this-is-a-test-topic/9");
    await click(".topic-post[data-post-number='1'] button.reply");

    assert
      .dom("#reply-control.open")
      .isVisible("starts in open state by default");

    await click(".toggle-fullscreen");

    assert
      .dom("#reply-control.fullscreen")
      .isVisible("expands composer to full screen");

    assert
      .dom(".composer-fullscreen-prompt")
      .isVisible("the fullscreen prompt is visible");

    await click(".toggle-fullscreen");

    assert
      .dom("#reply-control.open")
      .isVisible("collapses composer to regular size");

    await fillIn(".d-editor-input", "This is a dirty reply");
    await click(".toggler");

    assert
      .dom("#reply-control.draft")
      .isVisible("collapses composer to draft bar");

    await click("#reply-control");

    assert
      .dom("#reply-control.open")
      .isVisible("from draft, it expands composer back to open state");
  });

  test("Composer fullscreen submit button", async function (assert) {
    updateCurrentUser({ admin: false });

    await visit("/t/this-is-a-test-topic/9");
    await click(".topic-post[data-post-number='1'] button.reply");

    assert.dom("#reply-control.open").exists("starts in open state by default");

    await click(".toggle-fullscreen");

    assert
      .dom("#reply-control button.create")
      .exists("shows composer submit button in fullscreen");

    await fillIn(".d-editor-input", "too short");
    await click("#reply-control button.create");

    assert
      .dom("#reply-control.open")
      .exists("goes back to open state if there's errors");
  });

  module(
    "Composer can switch between new topic and new PM in different contexts",
    function () {
      test("within post/topic context", async function (assert) {
        const composer = this.owner.lookup("service:composer");

        await visit("/t/this-is-a-test-topic/54081");
        await click(".topic-post[data-post-number='1'] button.reply");
        await click(".composer-actions-trigger");
        assert
          .dom(
            ".composer-actions-dropdown [data-action-id='create_private_message']"
          )
          .doesNotExist("New message option is not present when in reply mode");
        await click(".composer-actions-trigger");

        await visit("/");
        await composer.openNewTopic();
        await settled();
        await click(".composer-actions-trigger");
        assert
          .dom(".composer-actions-dropdown [data-action-id='reply_to_topic']")
          .doesNotExist(
            "stale topic context is cleared when opening a fresh new-topic composer"
          );
        assert
          .dom(".composer-actions-dropdown [data-action-id='reply_to_post']")
          .doesNotExist(
            "stale post context is cleared when opening a fresh new-topic composer"
          );

        await click("[data-action-id='create_private_message']");
        assert
          .dom(".save-or-cancel button")
          .hasText(i18n("composer.create_pm"));

        await click(".composer-actions-trigger");
        await click("[data-action-id='create_topic']");
        assert
          .dom(".save-or-cancel button")
          .hasText(i18n("composer.create_topic"));
      });

      test("fresh new message clears stale reply context", async function (assert) {
        const composer = this.owner.lookup("service:composer");

        await visit("/t/this-is-a-test-topic/54081");
        await click(".topic-post[data-post-number='1'] button.reply");

        await visit("/");
        await composer.openNewMessage({ recipients: "shade" });
        await settled();

        await click(".composer-actions-trigger");
        assert
          .dom(".composer-actions-dropdown [data-action-id='reply_to_topic']")
          .doesNotExist(
            "stale topic context is cleared when opening a fresh message composer"
          );
        assert
          .dom(".composer-actions-dropdown [data-action-id='reply_to_post']")
          .doesNotExist(
            "stale post context is cleared when opening a fresh message composer"
          );
      });

      test("topic context is cleared after a successful save", async function (assert) {
        await visit("/t/internationalization-localization/280");
        await click("article#post_3 button.reply");
        await fillIn(".d-editor-input", "this is a successful reply");
        await click("#reply-control button.create");

        await visit("/");
        await click("#create-topic");
        await click(".composer-actions-trigger");

        assert
          .dom(".composer-actions-dropdown [data-action-id='reply_to_topic']")
          .doesNotExist(
            "reply_to_topic is not surfaced after the previous composer was saved"
          );
        assert
          .dom(".composer-actions-dropdown [data-action-id='reply_to_post']")
          .doesNotExist(
            "reply_to_post is not surfaced after the previous composer was saved"
          );
      });
    }
  );

  test("Composer can toggle between reply and createTopic", async function (assert) {
    updateCurrentUser({ admin: true });
    await visit("/t/this-is-a-test-topic/54081");
    await click(".topic-post[data-post-number='1'] button.reply");

    await click(".composer-actions-trigger");
    await click(".composer-toggle-whisper .d-toggle-switch__checkbox");

    assert
      .dom(
        ".composer-toggle-whisper .d-toggle-switch__checkbox[aria-checked='true']"
      )
      .exists("sets the post type to whisper");
    await click(".composer-actions-trigger");

    await visit("/");
    assert.dom("#create-topic").exists("the create topic button is visible");

    await click("#create-topic");
    assert
      .dom(".composer-whisper-indicator.--whispering")
      .doesNotExist("should reset the state of the composer's model");
    assert
      .dom(".save-or-cancel button .d-icon-far-eye-slash")
      .doesNotExist("the save button should not use the whisper icon");

    await click(".composer-actions-trigger");
    await click(".composer-toggle-unlisted .d-toggle-switch__checkbox");

    assert
      .dom(
        ".composer-toggle-unlisted .d-toggle-switch__checkbox[aria-checked='true']"
      )
      .exists("sets the topic to unlisted");

    await visit("/t/this-is-a-test-topic/9");

    await click(".topic-post[data-post-number='1'] button.reply");
    assert
      .dom(".composer-whisper-indicator.--whispering")
      .doesNotExist("should reset the state of the composer's model");
    assert
      .dom(".composer-whisper-indicator.--public")
      .exists("the closed-state whisper indicator shows the reply is public");
  });

  test("Composer whisper toggle not shown when replying to whisper", async function (assert) {
    await visit("/t/topic-with-whisper/960");

    await click(".topic-post[data-post-number='3'] button.reply");
    await click(".composer-actions-trigger");
    assert
      .dom(".composer-toggle-whisper")
      .doesNotExist("whisper toggle is not available when reply to whisper");
    await click(".composer-actions-trigger");

    await click(".composer-actions-trigger");
    await click("[data-action-id='reply_to_topic']");

    await click(".composer-actions-trigger");
    assert
      .dom(".composer-toggle-whisper")
      .exists("whisper toggle is available when reply to topic");
  });

  test("Composer whisper toggle available when replying to topic after whisper", async function (assert) {
    await visit("/t/topic-with-whisper/54081");

    await click(".topic-post[data-post-number='3'] button.reply");
    await click("#reply-control .discard-button");
    await click(".timeline-footer-controls button.create");

    await click(".composer-actions-trigger");
    assert
      .dom(".composer-toggle-whisper")
      .exists("whisper toggle is available when reply to topic");
  });

  test("Composer restores whisper state from draft", async function (assert) {
    pretender.get("/drafts/topic_9.json", function () {
      return response(200, {
        draft: JSON.stringify({
          reply: "draft with whisper",
          action: "reply",
          whisper: true,
        }),
        draft_sequence: 1,
      });
    });

    await visit("/t/this-is-a-test-topic/9");
    await click(".topic-post[data-post-number='2'] button.reply");

    assert
      .dom("#reply-control.composing-whisper")
      .exists("composer shows whisper styling from draft");
  });

  test("Composer draft with dirty reply can toggle to edit", async function (assert) {
    await visit("/t/this-is-a-test-topic/9");

    await click(".topic-post[data-post-number='1'] button.reply");
    await fillIn(".d-editor-input", "This is a dirty reply");
    await click(".toggler");
    await click(".topic-post[data-post-number='2'] button.edit");
    assert
      .dom(".discard-draft-modal.d-modal")
      .exists("pops up a confirmation dialog");
    assert
      .dom(".d-modal__footer .discard-draft-modal__cancel-btn")
      .hasText(i18n("cancel_value"), "has Cancel button");
    await click(".d-modal__footer .discard-draft-modal__discard-btn");
    assert
      .dom(".d-editor-input")
      .hasValue(
        /^This is the second post\./,
        "populates the input with the post text"
      );
  });

  test("Composer shows Discard draft confirmation dialog in new context (when creating a new topic)", async function (assert) {
    await visit("/t/this-is-a-test-topic/9");

    await click(".topic-post[data-post-number='1'] button.reply");
    await fillIn(".d-editor-input", "This is a dirty reply");

    await click("#site-logo");
    await click("#create-topic");

    assert
      .dom(".discard-draft-modal.d-modal")
      .exists("pops up a confirmation dialog");
    assert
      .dom(".d-modal__footer .discard-draft-modal__discard-btn")
      .hasText(i18n("post.cancel_composer.discard"), "has Discard button");
    assert
      .dom(".d-modal__footer .discard-draft-modal__cancel-btn")
      .hasText(i18n("cancel_value"), "has Cancel button");
  });

  test("Does not check for existing draft", async function (assert) {
    await visit("/t/internationalization-localization/280");

    await click(".topic-post[data-post-number='1'] button.show-more-actions");
    await click(".topic-post[data-post-number='1'] button.edit");

    assert.dom(".dialog-body").doesNotExist("does not open the dialog");
    assert.dom(".d-editor-input").exists("the composer input is visible");
    assert.dom(".d-editor-input").hasValue(/^Any plans to support/);
  });

  test("Can switch states without abandon popup", async function (assert) {
    await visit("/t/internationalization-localization/280");

    const longText = "a".repeat(256);

    sinon.stub(Draft, "get").resolves({
      draft: null,
      draft_sequence: 0,
    });

    await click(".btn-primary.create.btn");

    await fillIn(".d-editor-input", longText);

    assert
      .dom(".composer-actions-trigger")
      .includesText(
        i18n("composer.composer_actions.reply_to_topic.trigger"),
        "the mode should be: reply to topic"
      );

    await click("article#post_3 button.reply");

    await click(".composer-actions-trigger");
    await click("[data-action-id='reply_as_new_topic']");

    assert.dom(".d-modal__body").doesNotExist("abandon popup shouldn't come");

    assert
      .dom(".d-editor-input")
      .includesValue(longText, "entered text should still be there");

    assert
      .dom(".composer-actions-trigger")
      .includesText(
        i18n("composer.composer_actions.create_topic.label"),
        "mode should have changed to create topic"
      );
  });

  test("Does not replace recipient when another draft exists", async function (assert) {
    sinon.stub(Draft, "get").resolves({
      draft:
        '{"reply":"hello","action":"privateMessage","title":"hello","categoryId":null,"archetypeId":"private_message","metaData":null,"recipients":"codinghorror","composerTime":9159,"typingTime":2500}',
      draft_sequence: 0,
    });

    await visit("/u/charlie");
    await click("button.compose-pm");

    const privateMessageUsers = selectKit("#private-message-users");
    assert.strictEqual(privateMessageUsers.header().value(), "charlie");

    await click("#reply-control .discard-button");
    assert.dom(".d-editor-input").doesNotExist();
  });

  test("Deleting the text content of the first post in a private message", async function (assert) {
    await visit("/t/34");

    await click("#post_1 .d-icon-ellipsis");
    await click("#post_1 .d-icon-pencil");
    await fillIn(".d-editor-input", "");

    assert
      .dom(".d-editor-container textarea")
      .hasAttribute(
        "placeholder",
        i18n("composer.reply_placeholder"),
        "should not block because of missing category"
      );
  });

  test("modified placeholder with composer-editor-reply-placeholder is rendered", async function (assert) {
    withPluginApi((api) => {
      api.registerValueTransformer("composer-editor-reply-placeholder", () => {
        return "modified_value";
      });
    });

    await visit("/t/34");
    await click("article#post_3 button.reply");

    assert
      .dom(".d-editor-container textarea")
      .hasAttribute("placeholder", i18n("modified_value"));
  });

  test("reply button has envelope icon when replying to private message", async function (assert) {
    await visit("/t/34");
    await click("article#post_3 button.reply");
    assert
      .dom(".save-or-cancel button.create")
      .hasText(i18n("composer.create_pm"), "reply button says Message");
    assert
      .dom(".save-or-cancel button.create svg.d-icon-envelope")
      .exists("reply button has envelope icon");
  });

  test("edit button when editing a post in a PM", async function (assert) {
    await visit("/t/34");
    await click("article#post_3 button.show-more-actions");
    await click("article#post_3 button.edit");

    assert
      .dom(".save-or-cancel button.create")
      .hasText(i18n("composer.save_edit"), "save button says Save Edit");
    assert
      .dom(".save-or-cancel button.create svg.d-icon-pencil")
      .exists("save button has pencil icon");
  });

  test("Shows duplicate_link notice", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");

    this.container.lookup("service:composer").set(
      "linkLookup",
      new LinkLookup({
        "github.com": {
          domain: "github.com",
          username: "system",
          posted_at: "2021-01-01T12:00:00.000Z",
          post_number: 1,
        },
      })
    );

    await fillIn(".d-editor-input", "[](https://discourse.org)");
    assert.dom(".composer-popup").doesNotExist();

    await fillIn(".d-editor-input", "[quote][](https://github.com)[/quote]");
    assert.dom(".composer-popup").doesNotExist();

    await fillIn(".d-editor-input", "[](https://github.com)");
    assert.dom(".composer-popup").exists();
  });

  test("Shows the 'group_mentioned' notice", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");

    await fillIn(".d-editor-input", "[quote]\n@staff\n[/quote]");
    assert
      .dom(".composer-popup")
      .doesNotExist("Doesn't show the 'group_mentioned' notice in a quote");

    await fillIn(".d-editor-input", "@staff");
    assert.dom(".composer-popup").exists("shows the 'group_mentioned' notice");
  });

  test("Does not save invalid draft", async function (assert) {
    updateCurrentUser({ admin: false });
    this.siteSettings.min_first_post_length = 20;

    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "Something");
    await fillIn(".d-editor-input", "Something");
    await click("button.create");
    assert.dom(".d-editor-textarea-wrapper .popup-tip.bad").hasText(
      i18n("composer.error.post_length.other", {
        count: this.siteSettings.min_first_post_length,
      }),
      "shows error"
    );
  });

  test("Allows short replies for whispers and admins", async function (assert) {
    this.siteSettings.min_post_length = 20;

    await visit("/t/this-is-a-test-topic/9");
    await click(".topic-post[data-post-number='1'] button.reply");
    await fillIn(".d-editor-input", "ok");
    await click("#reply-control button.create");

    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.bad")
      .doesNotExist("admin can submit a short reply without length error");

    updateCurrentUser({ admin: false });

    await click(".topic-post[data-post-number='1'] button.reply");
    await fillIn(".d-editor-input", "ok");
    await click("#reply-control button.create");

    assert.dom(".d-editor-textarea-wrapper .popup-tip.bad").hasText(
      i18n("composer.error.post_length.other", {
        count: this.siteSettings.min_post_length,
      }),
      "non-admin regular reply shows minimum length error"
    );

    await click(".composer-actions-trigger");
    await click(".composer-toggle-whisper .d-toggle-switch__checkbox");
    await click("#reply-control button.create");

    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.bad")
      .doesNotExist("toggling whisper allows submitting a short reply");
  });

  test("Saves drafts that only contain quotes", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");

    await fillIn(".d-editor-input", "[quote]some quote[/quote]");

    await click(".discard-button");
    assert.dom(".discard-draft-modal").exists();
  });

  test("Discard drafts modal can be dismissed via keyboard", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");

    await fillIn(".d-editor-input", "[quote]some quote[/quote]");

    await click(".discard-button");
    assert.dom(".discard-draft-modal").exists();

    await triggerKeyEvent(".discard-draft-modal", "keydown", "Escape");

    assert.dom(".discard-draft-modal").doesNotExist();

    assert
      .dom(".d-editor-input")
      .hasValue(
        "[quote]some quote[/quote]",
        "composer textarea is not cleared"
      );
  });
});

acceptance(`Composer - Customizations`, function (needs) {
  needs.user();
  needs.site({ can_tag_topics: true });

  function customComposerAction(composer) {
    const tags = composer.tags || [];
    const hasMonkey = tags.some(
      (t) => (typeof t === "string" ? t : t.name) === "monkey"
    );
    return hasMonkey && composer.action === CREATE_TOPIC;
  }

  needs.hooks.beforeEach(() => {
    withPluginApi((api) => {
      api.customizeComposerText({
        actionTitle(model) {
          if (customComposerAction(model)) {
            return "custom text";
          }
        },

        saveLabel(model) {
          if (customComposerAction(model)) {
            return "composer.emoji";
          }
        },
      });
    });
  });

  test("Supports text customization", async function (assert) {
    await visit("/");
    await click("#create-topic");
    assert
      .dom(".composer-actions-trigger")
      .includesText(
        i18n("composer.composer_actions.create_topic.label"),
        "trigger shows create topic label"
      );
    assert.dom(".save-or-cancel button").hasText(i18n("composer.create_topic"));
    const tags = selectKit(".mini-tag-chooser");
    await tags.expand();
    await tags.selectRowByName("monkey");
    assert.dom(".composer-actions-trigger").includesText("custom text");
    assert.dom(".save-or-cancel button").hasText(i18n("composer.emoji"));
  });
});

acceptance(`Composer - Error Extensibility`, function (needs) {
  needs.user();
  needs.settings({
    general_category_id: 1,
    default_composer_category: 1,
  });

  needs.hooks.beforeEach(() => {
    withPluginApi((api) => {
      api.addComposerSaveErrorCallback((error) => {
        if (error.match(/PLUGIN_XYZ ERROR/)) {
          // handle error
          return true;
        }
        return false;
      });
    });
  });

  test("Create a topic with server side errors handled by a plugin", async function (assert) {
    pretender.post("/posts", function () {
      return response(422, { errors: ["PLUGIN_XYZ ERROR"] });
    });

    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "this title triggers an error");
    await fillIn(".d-editor-input", "this is the *content* of a post");
    await click("#reply-control button.create");
    assert.dom(".dialog-body").doesNotExist("does not pop up an error message");
  });

  test("Create a topic with server side errors not handled by a plugin", async function (assert) {
    pretender.post("/posts", function () {
      return response(422, { errors: ["PLUGIN_ABC ERROR"] });
    });

    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "this title triggers an error");
    await fillIn(".d-editor-input", "this is the *content* of a post");
    await click("#reply-control button.create");
    assert.dom(".dialog-body").exists("pops up an error message");
    assert
      .dom(".dialog-body")
      .hasText(/PLUGIN_ABC ERROR/, "contains the server side error text");
    await click(".dialog-footer .btn-primary");
    assert.dom(".dialog-body").doesNotExist("dismisses the error");
    assert.dom(".d-editor-input").exists("the composer input is visible");
  });
});

acceptance(`Composer - Focus Open and Closed`, function (needs) {
  needs.user();
  needs.settings({
    allow_uncategorized_topics: true,
  });

  test("Focusing a composer which is not open with create topic", async function (assert) {
    await visit("/t/internationalization-localization/280");

    const composer = this.container.lookup("service:composer");
    await composer.focusComposer({ fallbackToNewTopic: true });

    await settled();
    assert.dom(".d-editor-input").isFocused("composer is open and focused");
    assert.strictEqual(composer.model.action, Composer.CREATE_TOPIC);
  });

  test("Focusing a composer which is not open with create topic and append text", async function (assert) {
    await visit("/t/internationalization-localization/280");

    const composer = this.container.lookup("service:composer");
    await composer.focusComposer({
      fallbackToNewTopic: true,
      insertText: "this is appended",
    });

    await settled();
    assert.dom(".d-editor-input").isFocused("composer is open and focused");
    assert.dom("textarea.d-editor-input").hasValue("this is appended");
  });

  test("Focusing a composer which is already open", async function (assert) {
    await visit("/");
    await click("#create-topic");

    const composer = this.container.lookup("service:composer");
    await composer.focusComposer();

    await settled();
    assert.dom(".d-editor-input").isFocused("composer is open and focused");
  });

  test("Focusing a composer which is already open and append text", async function (assert) {
    await visit("/");
    await click("#create-topic");

    const composer = this.container.lookup("service:composer");
    await composer.focusComposer({
      insertText: "this is some appended text",
    });

    await settled();
    assert.dom(".d-editor-input").isFocused("composer is open and focused");
    assert
      .dom("textarea.d-editor-input")
      .hasValue("this is some appended text");
  });

  test("Focusing a composer which is not open that has a draft", async function (assert) {
    await visit("/t/this-is-a-test-topic/9");

    await click(".topic-post[data-post-number='1'] button.edit");
    await fillIn(".d-editor-input", "This is a dirty reply");
    await click(".toggle-minimize");

    const composer = this.container.lookup("service:composer");
    await composer.focusComposer({
      insertText: "this is some appended text",
    });

    await settled();
    assert.dom(".d-editor-input").isFocused("composer is open and focused");
    assert
      .dom("textarea.d-editor-input")
      .hasValue("This is a dirty reply\n\nthis is some appended text");
  });
});

// Default Composer Category tests
acceptance(`Composer - Default category`, function (needs) {
  needs.user();
  needs.settings({
    general_category_id: 1,
    default_composer_category: 2,
  });
  needs.site({
    categories: [
      {
        id: 1,
        name: "General",
        slug: "general",
        permission: 1,
        topic_template: null,
      },
      {
        id: 2,
        name: "test too",
        slug: "test-too",
        permission: 1,
        topic_template: null,
      },
    ],
  });

  test("Default category is selected over general category", async function (assert) {
    await visit("/");
    await click("#create-topic");
    assert.strictEqual(selectKit(".category-chooser").header().value(), "2");
    assert.strictEqual(
      selectKit(".category-chooser").header().name(),
      "test too"
    );
  });
});

acceptance(`Composer - Uncategorized category`, function (needs) {
  needs.user();
  needs.settings({
    general_category_id: -1, // For sites that never had this seeded
    default_composer_category: -1, // For sites that never had this seeded
    allow_uncategorized_topics: true,
  });
  needs.site({
    categories: [
      {
        id: 1,
        name: "General",
        slug: "general",
        permission: 1,
        topic_template: null,
      },
      {
        id: 2,
        name: "test too",
        slug: "test-too",
        permission: 1,
        topic_template: null,
      },
    ],
  });

  test("Uncategorized category is selected", async function (assert) {
    await visit("/");
    await click("#create-topic");
    assert.strictEqual(selectKit(".category-chooser").header().value(), null);
  });
});

acceptance(`Composer - default category not set`, function (needs) {
  needs.user();
  needs.settings({
    default_composer_category: "",
  });
  needs.site({
    categories: [
      {
        id: 1,
        name: "General",
        slug: "general",
        permission: 1,
        topic_template: null,
      },
      {
        id: 2,
        name: "test too",
        slug: "test-too",
        permission: 1,
        topic_template: null,
      },
    ],
  });

  test("Nothing is selected", async function (assert) {
    await visit("/");
    await click("#create-topic");
    assert.strictEqual(selectKit(".category-chooser").header().value(), null);
    assert.strictEqual(
      selectKit(".category-chooser").header().name(),
      i18n("category.choose")
    );
  });
});
// END: Default Composer Category tests

acceptance(`composer buttons API`, function (needs) {
  needs.user();
  needs.settings({
    allow_uncategorized_topics: true,
  });
  needs.pretender((server, helper) => {
    server.get("/drafts/topic_280.json", function () {
      return helper.response(200, { draft: null });
    });
  });

  test("gate: toolbar and save button titles carry the shortcut with a keyboard", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");

    const bold = formatShortcut("mod+b");
    assert
      .dom(".toolbar__button.bold")
      .hasAttribute("title", `${i18n("composer.bold_title")} (${bold.label})`)
      .hasAttribute("aria-keyshortcuts", bold.aria);
    assert.dom(".save-or-cancel .create").hasAttribute(
      "title",
      i18n("composer.submit_shortcut_title", {
        shortcut: formatShortcut("mod+enter").label,
      })
    );
  });

  test("gate: toolbar and save button titles drop the shortcut without a keyboard", async function (assert) {
    sinon.stub(capabilities, "hasKeyboard").get(() => false);

    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");

    assert
      .dom(".toolbar__button.bold")
      .hasAttribute("title", i18n("composer.bold_title"))
      .doesNotHaveAttribute("aria-keyshortcuts");
    assert
      .dom(".save-or-cancel .create")
      .doesNotHaveAttribute("title")
      .doesNotHaveAttribute("aria-keyshortcuts");
  });

  test("gate: an option without a label keeps the shortcut in its title", async function (assert) {
    withPluginApi((api) => {
      api.addComposerToolbarPopupMenuOption({
        action: () => {},
        shortcut: "alt+b",
        icon: "far-bold",
        name: "icon-only",
        title: "some_title",
      });
    });

    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");
    await click(".toolbar-menu__options-trigger");

    const shortcut = formatShortcut("mod+alt+b");
    assert
      .dom("[data-name='icon-only']")
      .hasAttribute("title", `${i18n("some_title")} (${shortcut.label})`)
      .hasAttribute("aria-keyshortcuts", shortcut.aria);
    assert.dom("[data-name='icon-only'] .d-shortcut").doesNotExist();
  });

  test("buttons can support a shortcut", async function (assert) {
    withPluginApi((api) => {
      api.addComposerToolbarPopupMenuOption({
        action: (toolbarEvent) => {
          toolbarEvent.applySurround("**", "**");
        },
        shortcut: "alt+b",
        icon: "far-bold",
        name: "bold",
        title: "some_title",
        label: "some_label",

        condition: () => {
          return true;
        },
      });
    });

    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");
    await fillIn(".d-editor-input", "hello the world");

    const editor = find(".d-editor-input");
    editor.setSelectionRange(6, 9); // select the text input in the composer

    await triggerKeyEvent(".d-editor-input", "keydown", "B", {
      altKey: true,
      ...metaModifier,
    });

    assert
      .dom(".d-editor-input")
      .hasValue("hello **the** world", "adds the bold");

    await click(".toolbar-menu__options-trigger");

    const shortcut = formatShortcut("mod+alt+b");
    const row = find("[data-name='bold']");
    assert
      .dom(row)
      .hasAttribute(
        "title",
        i18n("some_title"),
        "keeps the shortcut out of the title, since the row draws and announces it"
      );
    assert
      .dom(row)
      .hasAttribute(
        "aria-keyshortcuts",
        shortcut.aria,
        "announces the shortcut in its localized spoken form"
      );
    assert
      .dom(".d-button-label__text", row)
      .hasText(i18n("some_label"), "shows the label");
    assert
      .dom(".d-shortcut__key", row)
      .exists({ count: shortcut.keys.length }, "draws one keycap per key");
    assert
      .dom(".d-shortcut", row)
      .hasText(
        shortcut.keys
          .map((key) =>
            key.name === key.label ? key.label : `${key.label} ${key.name}`
          )
          .join(" "),
        "draws each key with its spoken name"
      );
  });

  test("buttons with shortcuts can have their shortcut in title conditionally hidden", async function (assert) {
    withPluginApi((api) => {
      api.onToolbarCreate((toolbar) => {
        toolbar.addButton({
          id: "smile",
          group: "extras",
          name: "smile",
          icon: "far-face-smile",
          title: "cheese",
          shortcut: "ALT+S",
          hideShortcutInTitle: true,
        });
      });
    });

    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");
    await fillIn(".d-editor-input", "hello the world");

    assert
      .dom(".d-editor-button-bar .smile")
      .hasAttribute(
        "title",
        i18n("cheese"),
        "shows the title without the shortcut"
      );
  });

  test("buttons can support a shortcut that triggers a custom action", async function (assert) {
    withPluginApi((api) => {
      api.onToolbarCreate((toolbar) => {
        toolbar.addButton({
          id: "smile",
          group: "extras",
          icon: "far-face-smile",
          shortcut: "ALT+S",
          shortcutAction: (toolbarEvent) => {
            toolbarEvent.addText(":smile: from keyboard");
          },
          sendAction: (event) => {
            event.addText(":smile: from click");
          },
        });
      });
    });

    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");

    const editor = find(".d-editor-input");
    await triggerKeyEvent(".d-editor-input", "keydown", "S", {
      altKey: true,
      ...metaModifier,
    });

    assert.dom(editor).hasValue(":smile: from keyboard");
  });

  test("buttons with conditions should not trigger shortcut actions when condition is false", async function (assert) {
    withPluginApi((api) => {
      api.onToolbarCreate((toolbar) => {
        toolbar.addButton({
          id: "smile",
          group: "extras",
          icon: "far-face-smile",
          shortcut: "ALT+S",
          shortcutAction: (toolbarEvent) => {
            toolbarEvent.addText(":smile: from keyboard");
          },
          condition: () => false,
        });
      });
    });

    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");

    const editor = find(".d-editor-input");
    await triggerKeyEvent(".d-editor-input", "keydown", "S", {
      altKey: true,
      ...metaModifier,
    });

    assert.dom(editor).hasValue("");
  });

  test("buttons with conditions should trigger shortcut actions when condition is true", async function (assert) {
    withPluginApi((api) => {
      api.onToolbarCreate((toolbar) => {
        toolbar.addButton({
          id: "smile",
          group: "extras",
          icon: "far-face-smile",
          shortcut: "ALT+S",
          shortcutAction: (toolbarEvent) => {
            toolbarEvent.addText(":smile: from keyboard");
          },
          condition: () => true,
        });
      });
    });

    await visit("/t/internationalization-localization/280");
    await click(".post-controls button.reply");

    const editor = find(".d-editor-input");
    await triggerKeyEvent(".d-editor-input", "keydown", "S", {
      altKey: true,
      ...metaModifier,
    });

    assert.dom(editor).hasValue(":smile: from keyboard");
  });

  test("buttons can be added conditionally", async function (assert) {
    withPluginApi((api) => {
      api.addComposerToolbarPopupMenuOption({
        action: (toolbarEvent) => {
          toolbarEvent.applySurround("**", "**");
        },
        icon: "far-bold",
        label: "some_label",
        condition: (composer) => {
          return composer.model.creatingTopic;
        },
      });
    });

    await visit("/t/internationalization-localization/280");

    await click(".post-controls button.reply");
    assert.dom(".d-editor-input").exists("the composer input is visible");

    const expectedName = "[en.some_label]";
    await click(".toolbar-menu__options-trigger");

    assert
      .dom(`button[title="${expectedName}"]`)
      .doesNotExist("custom button is not displayed for reply");

    await click(".toolbar-menu__options-trigger");

    await visit("/latest");
    await click("#create-topic");

    await click(".toolbar-menu__options-trigger");

    assert
      .dom(`button[title="${expectedName}"]`)
      .exists("custom button is displayed for new topic");
  });

  test("modified name when replying to a post", async function (assert) {
    withPluginApi((api) => {
      api.registerValueTransformer(
        "composer-reply-options-user-link-name",
        () => {
          return "NewNameHere";
        }
      );
    });

    await visit("/t/34");
    await click("article#post_3 button.reply");

    assert.dom(".composer-actions-trigger").includesText("NewNameHere");
  });

  test("modified avatar when replying to a post", async function (assert) {
    withPluginApi((api) => {
      api.registerValueTransformer(
        "composer-reply-options-user-avatar-template",
        () => {
          return "/images/avatar.png?size={size}";
        }
      );
    });

    await visit("/t/34");
    await click("article#post_3 button.reply");

    const composer = this.owner.lookup("service:composer");
    assert.true(
      composer.model.replyOptions.userAvatar.includes("/images/avatar.png"),
      "reply avatar can be customized"
    );
  });

  test("modified avatar in quote", async function (assert) {
    withPluginApi((api) => {
      api.registerValueTransformer(
        "composer-editor-quoted-post-avatar-template",
        () => {
          return "/images/custom-quote-avatar.png?size={size}";
        }
      );
    });

    await visit("/t/34");
    await click("article#post_3 button.reply");
    await fillIn(
      ".d-editor-input",
      '[quote="charlie, post:1, topic:34"]\noriginal post content\n[/quote]'
    );

    assert
      .dom(".d-editor-preview .quote .title img")
      .hasAttribute(
        "src",
        /\/images\/custom-quote-avatar\.png/,
        "Quote avatar can be customized"
      );
  });
});

acceptance("Composer - Typing paused", function (needs) {
  needs.user();
  needs.settings({ allow_uncategorized_topics: true });

  function trackPauses(owner) {
    const paused = [];
    owner
      .lookup("service:app-events")
      .on("composer:typing-paused", (composer) => paused.push(composer.reply));
    return paused;
  }

  test("fires once the user pauses after an edit", async function (assert) {
    await visit("/");
    const paused = trackPauses(this.owner);
    await click("#create-topic");
    await fillIn(".d-editor-input", "Magic words");
    await triggerKeyEvent(".d-editor-input", "keyup", "S");

    assert.deepEqual(paused, ["Magic words"], "fires after the pause");

    await triggerKeyEvent(".d-editor-input", "keyup", "ArrowLeft");
    assert.deepEqual(paused, ["Magic words"], "ignores keys without edits");

    await fillIn(".d-editor-input", "Magic words and more");
    await triggerKeyEvent(".d-editor-input", "keyup", "E");
    assert.deepEqual(
      paused,
      ["Magic words", "Magic words and more"],
      "fires again after the next edit"
    );
  });

  test("fires right away at the end of a sentence", async function (assert) {
    await visit("/");
    const paused = trackPauses(this.owner);
    await click("#create-topic");
    await fillIn(".d-editor-input", "Food stand. ");

    // Dispatched directly so the assertion runs before the pause timer.
    document
      .querySelector(".d-editor-input")
      .dispatchEvent(new KeyboardEvent("keyup", { key: " ", bubbles: true }));
    assert.deepEqual(paused, ["Food stand. "], "fires immediately");

    await settled();
    assert.deepEqual(
      paused,
      ["Food stand. "],
      "the pause that follows doesn't fire again"
    );
  });

  test("editing earlier text waits for the pause", async function (assert) {
    await visit("/");
    const paused = trackPauses(this.owner);
    await click("#create-topic");
    await fillIn(".d-editor-input", "Hello world.\n");
    await triggerKeyEvent(".d-editor-input", "keyup", "Enter");

    await fillIn(".d-editor-input", "Hey, hello world.\n");
    document
      .querySelector(".d-editor-input")
      .dispatchEvent(new KeyboardEvent("keyup", { key: "y", bubbles: true }));
    assert.deepEqual(paused, ["Hello world.\n"], "doesn't fire right away");

    await settled();
    assert.deepEqual(
      paused,
      ["Hello world.\n", "Hey, hello world.\n"],
      "fires after the pause"
    );
  });
});

async function insertAiContent(type) {
  await click(".toolbar-menu__options-trigger");
  await click("[data-name='ai-content']");
  await click(`[data-name='ai-content-${type}']`);
  await waitUntil(() => !find(".toolbar-menu__options-content"), {
    timeoutMessage: "the composer + menu closes after selecting AI content",
  });
}

acceptance("Composer - Insert AI content | Markdown editor", function (needs) {
  needs.user({
    "user_option.composition_mode": USER_OPTION_COMPOSITION_MODES.markdown,
  });

  test("hides the AI content menu when labelling is disabled", async function (assert) {
    this.siteSettings.enable_ai_content_labelling_in_composer = false;

    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");
    await click(".toolbar-menu__options-trigger");

    assert
      .dom("[data-name='ai-content']")
      .doesNotExist("the AI content submenu is hidden");
  });

  test("inserts a marked code block and quote", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");
    await fillIn(".d-editor-input", "Introduction");

    await insertAiContent("code");
    await waitUntil(() => find(".d-editor-input").value.includes("``` ai"));
    const textarea = find(".d-editor-input");
    const codeStart = "Introduction\n\n``` ai\n".length;
    assert.deepEqual(
      [textarea.selectionStart, textarea.selectionEnd],
      [codeStart, codeStart],
      "the cursor is on the blank line inside the code fence"
    );
    textarea.setSelectionRange(textarea.value.length, textarea.value.length);

    await insertAiContent("quote");
    await waitUntil(() => find(".d-editor-input").value.includes("> [!AI]"));

    assert
      .dom(".d-editor-input")
      .hasValue(
        "Introduction\n\n``` ai\n\n```\n\n> [!AI]\n> AI content\n",
        "the standalone code fence is empty and both blocks retain their AI markers"
      );
    assert
      .dom(".toolbar-menu__ai-content-content")
      .doesNotExist("the submenu closes after insertion");
    assert
      .dom(".toolbar-menu__options-content")
      .doesNotExist("the + menu closes after insertion");
  });

  test("wraps selected multiline Markdown in an AI code block", async function (assert) {
    const selected = "const first = 1;\n  const second = 2;";

    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");
    await fillIn(".d-editor-input", selected);
    find(".d-editor-input").setSelectionRange(0, selected.length);

    await insertAiContent("code");
    await waitUntil(() => find(".d-editor-input").value.includes("``` ai"));

    assert
      .dom(".d-editor-input")
      .hasValue(
        "``` ai\nconst first = 1;\n  const second = 2;\n```\n",
        "the selected lines and indentation replace the code placeholder"
      );
  });

  test("wraps only the selected Markdown in an AI quote", async function (assert) {
    const before = "Introduction\n";
    const selected = "First paragraph\n\nSecond paragraph";

    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");
    await fillIn(".d-editor-input", `${before}${selected}\nConclusion`);
    find(".d-editor-input").setSelectionRange(
      before.length,
      before.length + selected.length
    );

    await insertAiContent("quote");
    await waitUntil(() => find(".d-editor-input").value.includes("> [!AI]"));

    assert
      .dom(".d-editor-input")
      .hasValue(
        "Introduction\n\n> [!AI]\n> First paragraph\n>\n> Second paragraph\n\nConclusion",
        "the blank line stays inside the quote and outside text remains separate"
      );
  });
});

acceptance("Composer - Insert AI content | rich editor", function (needs) {
  needs.user({
    "user_option.composition_mode": USER_OPTION_COMPOSITION_MODES.rich,
  });

  test("inserts an empty editable code block with an AI badge", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");
    await waitFor("#reply-control .ProseMirror");

    await insertAiContent("code");
    const code = await waitFor(".ProseMirror pre[data-code-ai='true'] code");
    assert.dom(code).hasText("", "the AI-marked code block has no sample code");
    assert.dom(".ProseMirror").isFocused("the editor is ready for typing");
    document.execCommand("insertText", false, "echo hello");
    await settled();
    assert
      .dom(".ProseMirror pre[data-code-ai='true'] code")
      .hasText("echo hello", "typing lands inside the code block");
  });

  test("inserts a quote with an AI badge", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await waitFor("#reply-control .ProseMirror");

    await insertAiContent("quote");
    await waitFor(".ProseMirror blockquote");
    assert
      .dom(".ProseMirror blockquote[data-ai-generated='true'] p")
      .hasText("AI content", "the AI-marked quote contains the placeholder");
  });

  async function selectRichText(text) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .create");
    await waitFor("#reply-control .ProseMirror p");
    await focus(".ProseMirror");
    await selectText(".ProseMirror p");
    await paste(".ProseMirror", text, {
      types: ["text/plain"],
      files: [],
      getData: (type) => (type === "text/plain" ? text : ""),
    });
    await selectText(".ProseMirror p");
  }

  test("wraps selected rich text in an AI code block", async function (assert) {
    await selectRichText("const selected = true;");

    await insertAiContent("code");
    await waitFor(".ProseMirror pre");

    assert
      .dom(".ProseMirror pre[data-code-ai='true'] code")
      .hasText(
        "const selected = true;",
        "the marked code block uses the selection"
      );
  });

  test("wraps selected rich text in an AI quote", async function (assert) {
    await selectRichText("Selected for quoting");

    await insertAiContent("quote");
    await waitFor(".ProseMirror blockquote");

    assert
      .dom(".ProseMirror blockquote[data-ai-generated='true'] p")
      .hasText("Selected for quoting", "the marked quote uses the selection");
  });
});

acceptance("Composer - Insert AI content | mobile", function (needs) {
  needs.mobileView();
  needs.user({
    "user_option.composition_mode": USER_OPTION_COMPOSITION_MODES.markdown,
  });

  test("inserts a marked quote from the submenu", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click(".topic-post[data-post-number='1'] button.reply");
    await fillIn(".d-editor-input", "");
    await insertAiContent("quote");
    await waitUntil(() => find(".d-editor-input").value, {
      timeoutMessage: "the mobile composer receives the AI quote",
    });

    assert
      .dom(".d-editor-input")
      .hasValue(
        "> [!AI]\n> AI content\n",
        "the mobile submenu inserts the quote"
      );
    assert
      .dom(".toolbar-menu__options-content")
      .doesNotExist("both menus close");
  });
});
