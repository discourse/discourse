import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

acceptance("Composer topic featured links", function (needs) {
  needs.user();
  needs.settings({
    topic_featured_link_enabled: true,
    max_topic_title_length: 80,
    enable_markdown_linkify: true,
  });

  test("onebox with title", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "http://www.example.com/has-title.html");
    assert
      .dom(".d-editor-preview")
      .includesHtml("onebox", "pastes the link into the body and previews it");
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.good")
      .exists("the body is now good");
    assert
      .dom(".title-input input")
      .hasValue("An interesting article", "title is from the oneboxed article");
  });

  test("featured link after body content is entered", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "Existing topic title");
    await selectKit(".category-chooser").expand();
    await selectKit(".category-chooser").selectRowByValue(2);
    await fillIn(".d-editor-input", "this is the content of a new topic post");
    await fillIn("#reply-title", "http://www.example.com/has-title.html");

    assert
      .dom(".title-input input")
      .hasValue("An interesting article", "title is from the oneboxed article");
    assert
      .dom(".d-editor-input")
      .hasValue(
        "this is the content of a new topic post\n\nhttp://www.example.com/has-title.html",
        "link is appended to existing body content"
      );
    assert
      .dom(".d-editor-preview")
      .includesHtml("onebox", "appended link previews as a onebox");

    const composer = this.owner.lookup("service:composer");

    assert.strictEqual(
      composer.model.featuredLink,
      "http://www.example.com/has-title.html",
      "featured link is set"
    );
  });

  test("clears the featured link when the body is emptied", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await selectKit(".category-chooser").expand();
    await selectKit(".category-chooser").selectRowByValue(2);
    await fillIn("#reply-title", "http://www.example.com/has-title.html");
    await fillIn(".d-editor-input", " ");
    await fillIn(".d-editor-input", "");

    const composer = this.owner.lookup("service:composer");
    assert.strictEqual(composer.model.featuredLink, null);
  });

  test("onebox result doesn't include a title", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "http://www.example.com/no-title.html");
    assert
      .dom(".d-editor-preview")
      .includesHtml("onebox", "pastes the link into the body and previews it");
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.good")
      .exists("the body is now good");
    assert
      .dom(".title-input input")
      .hasValue("http://www.example.com/no-title.html", "title is unchanged");
  });

  test("YouTube onebox with title", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "https://www.youtube.com/watch?v=dQw4w9WgXcQ");
    assert
      .dom(".title-input input")
      .hasValue(
        "Rick Astley - Never Gonna Give You Up (Video)",
        "title is from the oneboxed article"
      );
  });

  test("no onebox result", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "http://www.example.com/nope-onebox.html");
    assert
      .dom(".d-editor-preview")
      .includesHtml("onebox", "pastes the link into the body and previews it");
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.good")
      .exists("link is pasted into body");
    assert
      .dom(".title-input input")
      .hasValue(
        "http://www.example.com/nope-onebox.html",
        "title is unchanged"
      );
  });

  test("ignore internal links", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const title = "http://" + window.location.hostname + "/internal-page.html";
    await fillIn("#reply-title", title);
    assert
      .dom(".d-editor-preview")
      .doesNotIncludeHtml("onebox", "onebox preview doesn't show");
    assert.dom(".d-editor-input").hasNoValue("link isn't put into the post");
    assert.dom(".title-input input").hasValue(title, "title is unchanged");
  });

  test("link is longer than max title length", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn(
      "#reply-title",
      "http://www.example.com/has-title-and-a-url-that-is-more-than-80-characters-because-thats-good-for-seo-i-guess.html"
    );
    assert
      .dom(".d-editor-preview")
      .includesHtml("onebox", "pastes the link into the body and previews it");
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.good")
      .exists("the body is now good");
    assert
      .dom(".title-input input")
      .hasValue("An interesting article", "title is from the oneboxed article");
  });

  test("onebox with title but extra words in title field", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn("#reply-title", "http://www.example.com/has-title.html test");
    assert
      .dom(".d-editor-preview")
      .doesNotIncludeHtml("onebox", "onebox preview doesn't show");
    assert.dom(".d-editor-input").hasNoValue("link isn't put into the post");
    assert
      .dom(".title-input input")
      .hasValue(
        "http://www.example.com/has-title.html test",
        "title is unchanged"
      );
  });

  test("blank title for Twitter link", async function (assert) {
    await visit("/");
    await click("#create-topic");
    await fillIn(
      "#reply-title",
      "https://twitter.com/discourse/status/1357664660724482048"
    );
    assert
      .dom(".d-editor-preview")
      .includesHtml("onebox", "pastes the link into the body and previews it");
    assert
      .dom(".d-editor-textarea-wrapper .popup-tip.good")
      .exists("the body is now good");
    assert.dom(".title-input input").hasNoValue("title is blank");
  });
});

acceptance(
  "Composer topic featured links when uncategorized is not allowed",
  function (needs) {
    needs.user({ moderator: true, admin: false, trust_level: 1 });
    needs.settings({
      topic_featured_link_enabled: true,
      max_topic_title_length: 80,
      enable_markdown_linkify: true,
      allow_uncategorized_topics: false,
    });

    test("Pasting a link enables the text input area", async function (assert) {
      await visit("/");
      await click("#create-topic");
      assert
        .dom(".d-editor-textarea-wrapper.disabled")
        .exists("textarea is disabled");
      await fillIn("#reply-title", "http://www.example.com/has-title.html");
      assert
        .dom(".d-editor-preview")
        .includesHtml(
          "onebox",
          "pastes the link into the body and previews it"
        );
      assert
        .dom(".d-editor-textarea-wrapper .popup-tip.good")
        .exists("the body is now good");
      assert
        .dom(".title-input input")
        .hasValue(
          "An interesting article",
          "title is from the oneboxed article"
        );
      assert
        .dom(".d-editor-textarea-wrapper.disabled")
        .doesNotExist("textarea is enabled");
    });
  }
);
