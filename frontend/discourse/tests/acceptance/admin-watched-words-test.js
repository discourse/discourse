import {
  click,
  currentURL,
  fillIn,
  findAll,
  triggerKeyEvent,
  visit,
  waitFor,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { cloneJSON } from "discourse/lib/object";
import pretender, {
  fixturesByUrl,
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const NEW_WORDS =
  ".watched-word-form [data-identifier='watched-words'][data-trigger]";

acceptance("Admin - Watched Words", function (needs) {
  needs.user();

  // parity: watched-words.list.hidden-by-default
  // parity: watched-words.list.filter
  // parity: watched-words.list.filter.clear
  // parity: watched-words.list.show-words
  // parity: watched-words.empty-action-list
  test("list words in groups", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    assert.dom(".admin-watched-words .alert-error").doesNotExist();

    assert
      .dom(".watched-words-list")
      .doesNotExist("Don't show bad words by default.");

    assert
      .dom(".watched-words-list .watched-word")
      .doesNotExist("Don't show bad words by default.");

    await fillIn(".admin-controls .controls input[type=text]", "li");

    assert
      .dom(".watched-words-list .watched-word")
      .exists(
        { count: 1 },
        "When filtering, show words even if checkbox is unchecked."
      );

    await click(".admin-controls .controls .btn:not(.menu-toggle)");

    assert
      .dom(".admin-controls .controls input[type=text]")
      .hasValue("", "Clear empties the filter");
    assert
      .dom(".watched-words-list .watched-word")
      .doesNotExist("Clearing the filter hides words again.");

    await click(".show-words-checkbox");

    assert
      .dom(".watched-words-list .watched-word")
      .exists("Always show the words when checkbox is checked.");

    await click(".nav-stacked .censor a");

    assert.dom(".watched-words-list").exists();
    assert
      .dom(".watched-words-list .watched-word")
      .doesNotExist("Empty word list.");
  });

  // parity: watched-words.add
  test("add words", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    await click(".show-words-checkbox");
    await click(".select-kit-header.multi-select-header");

    await fillIn(".select-kit-filter input", "poutine");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");

    await fillIn(".select-kit-filter input", "cheese");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");

    assert
      .dom(".select-kit-header-wrapper .formatted-selection")
      .hasText("poutine, cheese", "has the correct words in the input field");

    await click(".watched-word-form .btn-primary");

    const words = findAll(".watched-words-list .watched-word span").map(
      (elem) => elem.innerText.trim()
    );

    assert.true(words.includes("poutine"), "has word 'poutine'");
    assert.true(words.includes("cheese"), "has word 'cheese'");
    assert.dom(".watched-words-list .case-sensitive").doesNotExist();
  });

  // parity: watched-words.add.moves-from-other-action
  test("a word that already has an action moves to the new one", async function (assert) {
    pretender.post("/admin/customize/watched_words.json", () =>
      response({
        words: [{ id: 5, word: "coupon", regexp: "coupon", action: "block" }],
      })
    );
    await visit("/admin/customize/watched_words/action/require_approval");
    await click(".show-words-checkbox");
    assert.dom(".watched-words-list").includesText("coupon");

    await click(".nav-stacked .block a");
    await click(".select-kit-header.multi-select-header");
    await fillIn(".select-kit-filter input", "coupon");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");
    await click(".watched-word-form .btn-primary");
    assert.dom(".watched-words-list").includesText("coupon");

    await click(".nav-stacked .require_approval a");
    assert.dom(".watched-words-list").doesNotIncludeText("coupon");
  });

  // parity: watched-words.add.disabled-while-saving
  test("disables the form while saving", async function (assert) {
    let release;
    const held = new Promise((resolve) => (release = resolve));
    pretender.post("/admin/customize/watched_words.json", async () => {
      await held;
      return response({
        id: 1,
        word: "poutine",
        action: "block",
        case_sensitive: false,
      });
    });

    await visit("/admin/customize/watched_words/action/block");
    await click(".select-kit-header.multi-select-header");
    await fillIn(".select-kit-filter input", "poutine");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");

    const submitted = click(".watched-word-form .btn-primary");
    await waitFor(".case-sensitivity-checkbox input:disabled");

    assert
      .dom(".case-sensitivity-checkbox input")
      .isDisabled("keeps the inputs disabled until the save finishes");

    release();
    await submitted;

    assert.dom(".case-sensitivity-checkbox input").isNotDisabled();
    assert
      .dom(".watched-word-form .success-message")
      .hasText(i18n("admin.watched_words.form.success"));

    await visit("/admin/customize/watched_words/action/censor");

    assert
      .dom(".watched-word-form .success-message")
      .doesNotExist("hides the message on another action's page");
  });

  // parity: watched-words.add.case-sensitive
  test("add case-sensitive words", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");
    assert
      .dom(".watched-word-form .btn-primary")
      .isDisabled("Add button is disabled by default");
    await click(".show-words-checkbox");

    await click(".select-kit-header.multi-select-header");
    await fillIn(".select-kit-filter input", "Discourse");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");

    await click(".case-sensitivity-checkbox");
    assert
      .dom(".watched-word-form .btn-primary")
      .isEnabled(
        "Add button should no longer be disabled after input is filled"
      );

    await click(".watched-word-form .btn-primary");
    assert
      .dom(".watched-words-list .watched-word .watched-word__content")
      .hasText("Discourse");
    assert
      .dom(".watched-words-list .watched-word .case-sensitive")
      .hasText(i18n("admin.watched_words.case_sensitive"));

    await click(".select-kit-header.multi-select-header");
    await fillIn(".select-kit-filter input", "discourse");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");
    await click(".case-sensitivity-checkbox");
    await click(".watched-word-form .btn-primary");

    assert
      .dom(".watched-words-list .watched-word .watched-word__content")
      .hasText("discourse");
    assert
      .dom(".watched-words-list .watched-word .case-sensitive")
      .hasText(i18n("admin.watched_words.case_sensitive"));
  });

  // parity: watched-words.download
  test("links the download to the current action", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    assert
      .dom(".download-link")
      .hasAttribute(
        "href",
        "/admin/customize/watched_words/action/block/download"
      );
  });

  // parity: watched-words.upload.result
  test("an uploaded file adds its words and says when something went wrong", async function (assert) {
    await visit("/admin/customize/watched_words/action/flag");
    assert.dom(".admin-nav .flag .count").hasText("(2)");

    const words = cloneJSON(
      fixturesByUrl["/admin/customize/watched_words.json"]
    );
    words.words.push({ id: 99, word: "uploaded", action: "flag" });
    pretender.get("/admin/customize/watched_words.json", () => response(words));
    await publishToMessageBus("/watched_words/upload", {
      words_updated: 1,
      errors: ["Line 2 is too long"],
    });

    assert.dom(".admin-nav .flag .count").hasText("(3)");
    assert.dom(".dialog-body").exists();
  });

  // parity: watched-words.clear-all
  test("clears all words of an action after confirming", async function (assert) {
    let cleared = false;
    pretender.delete("/admin/customize/watched_words/action/block.json", () => {
      cleared = true;
      return response({});
    });

    await visit("/admin/customize/watched_words/action/block");
    await click(".show-words-checkbox");
    await click(".clear-all");
    await click(".dialog-footer .btn-primary");

    assert.true(cleared);
    assert.dom(".watched-words-list .watched-word").doesNotExist();
  });

  // parity: watched-words.remove
  test("remove words", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");
    await click(".show-words-checkbox");

    assert.dom(".watched-words-list .watched-word").exists({ count: 3 });

    await click(`.delete-word-record`);

    assert.dom(".watched-words-list .watched-word").exists({ count: 2 });
  });

  // parity: watched-words.add.duplicate
  test("a word the search hides still counts as existing", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");
    await fillIn(".admin-controls .controls input[type=text]", "zzz");

    await click(".select-kit-header.multi-select-header");
    await fillIn(".select-kit-filter input", "anise");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");
    await click(".watched-word-form .btn-primary");

    assert
      .dom(".watched-word-form .success-message")
      .hasText(i18n("admin.watched_words.form.exists"));
  });

  test("a word counts as existing with its wildcards squeezed", async function (assert) {
    const list = cloneJSON(
      fixturesByUrl["/admin/customize/watched_words.json"]
    );
    list.words.push({
      id: 99,
      word: "fen*el",
      action: "block",
      case_sensitive: false,
    });
    pretender.get("/admin/customize/watched_words.json", () => response(list));

    await visit("/admin/customize/watched_words/action/block");
    await click(".select-kit-header.multi-select-header");
    await fillIn(".select-kit-filter input", "fen**el");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");
    await click(".watched-word-form .btn-primary");

    assert
      .dom(".watched-word-form .success-message")
      .hasText(
        i18n("admin.watched_words.form.exists"),
        "the server stores a run of wildcards as one"
      );
  });

  // parity: watched-words.test-modal
  test("test modal - replace", async function (assert) {
    await visit("/admin/customize/watched_words/action/replace");
    await click(".watched-word-test");
    await fillIn(".d-modal__body textarea", "Hi there!");

    assert.dom(".d-modal__body li .match").hasText("Hi");
    assert.dom(".d-modal__body li .replacement").hasText("hello");
  });

  test("watched words submit selected tags in the legacy shape and ask for regular expressions when they're on", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.siteSettings.watched_words_regular_expressions = true;
    await visit("/admin/customize/watched_words/action/tag");
    assert.dom(".watched-word-form .d-select").exists("renders DSelect");
    assert
      .dom(".watched-word-form .select-kit.tag-chooser")
      .doesNotExist("replaces the legacy tag chooser");

    await dSelect(NEW_WORDS).search("poutine");
    await triggerKeyEvent("#watched-word", "keydown", "Enter");

    const tags = dSelect(".watched-word-form .d-select-tag");
    await tags.selectByName("monkey");
    await tags.close();
    let data;
    pretender.post("/admin/customize/watched_words.json", (request) => {
      data = parsePostData(request.requestBody);
      return response({ words: [] });
    });
    await click(".watched-word-form .btn-primary");

    assert.strictEqual(
      data.replacement_tags["0.id"],
      "1",
      "submits the chosen tag id"
    );
    assert.strictEqual(
      data.replacement_tags["0.name"],
      "monkey",
      "submits the chosen tag name"
    );
    assert
      .dom("#watched-word")
      .hasAttribute(
        "placeholder",
        i18n("admin.watched_words.form.placeholder_regexp")
      );
  });

  test("adds words with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/customize/watched_words/action/block");
    await click(".show-words-checkbox");

    assert
      .dom("#watched-word")
      .hasAttribute(
        "placeholder",
        i18n("admin.watched_words.form.placeholder")
      );

    const newWords = dSelect(NEW_WORDS);
    await newWords.search("poutine");
    await triggerKeyEvent("#watched-word", "keydown", "Enter");
    await newWords.remove("poutine");
    await newWords.open();

    assert.strictEqual(
      newWords.options().find((option) => !option.selected)?.label,
      "poutine",
      "a removed word stays to be picked again"
    );

    await newWords.select("poutine");
    await newWords.close();
    await newWords.search("cheese");
    await triggerKeyEvent("#watched-word", "keydown", "Enter");

    assert.dSelect(NEW_WORDS).hasValue("poutine,cheese");

    await click(".watched-word-form .btn-primary");

    const words = findAll(".watched-words-list .watched-word span").map(
      (elem) => elem.innerText.trim()
    );
    assert.true(words.includes("poutine"), "has word 'poutine'");
    assert.true(words.includes("cheese"), "has word 'cheese'");
    assert.dSelect(NEW_WORDS).hasNoSelection("the form starts over");

    await newWords.open();

    assert.dSelect(newWords).hasOptions([], "a save starts the list over");
  });

  test("the new word field refuses a word the action already has or can't save", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const list = cloneJSON(
      fixturesByUrl["/admin/customize/watched_words.json"]
    );
    list.words.push({
      id: 99,
      word: "Fennel",
      action: "block",
      case_sensitive: true,
    });
    pretender.get("/admin/customize/watched_words.json", () => response(list));

    await visit("/admin/customize/watched_words/action/block");
    // The page's search hides the existing word from the list below the form.
    await fillIn(".admin-controls .controls input[type=text]", "zzz");

    const words = dSelect(NEW_WORDS);
    await words.search("Liquorice");

    assert
      .dSelect(words)
      .hasOptions([], "a word saved without case sensitivity matches any case");
    assert
      .dSelect(words)
      .hasMessage("empty", i18n("admin.watched_words.form.exists"));

    await words.search("Fennel");

    assert
      .dSelect(words)
      .hasOptions([], "a case-sensitive word matches its own spelling");

    await words.search("fennel");

    assert.strictEqual(words.options().length, 1, "but not another case");

    await words.search("liquorice2");

    assert.strictEqual(words.options().length, 1);

    await words.search("a".repeat(101));

    assert.dSelect(words).hasOptions([], "offers no word past the limit");
    assert
      .dSelect(words)
      .hasMessage(
        "empty",
        i18n("admin.watched_words.form.too_long", { max: 100 })
      );

    await words.search(`${"a".repeat(98)}***`);

    assert.strictEqual(
      words.options().length,
      1,
      "a run of wildcards counts once, as the server stores it"
    );
  });

  test("the new word field is disabled while saving", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    let release;
    const held = new Promise((resolve) => (release = resolve));
    pretender.post("/admin/customize/watched_words.json", async () => {
      await held;
      return response({
        id: 1,
        word: "poutine",
        action: "block",
        case_sensitive: false,
      });
    });

    await visit("/admin/customize/watched_words/action/block");
    await dSelect(NEW_WORDS).search("poutine");
    await triggerKeyEvent("#watched-word", "keydown", "Enter");

    const submitted = click(".watched-word-form .btn-primary");
    await waitFor(".case-sensitivity-checkbox input:disabled");

    assert.dSelect(NEW_WORDS).isDisabled();

    release();
    await submitted;
  });

  // parity: watched-words.test-modal
  test("test modal - tag", async function (assert) {
    await visit("/admin/customize/watched_words/action/tag");
    await click(".watched-word-test");
    await fillIn(".d-modal__body textarea", "Hello world!");

    assert.dom(".d-modal__body li .match").hasText("Hello");
    assert.dom(".d-modal__body li .tag").hasText("greeting");
  });

  // parity: watched-words.list.show-words
  test("showing/hiding words - tag", async function (assert) {
    await visit("/admin/customize/watched_words/action/tag");

    await click(".show-words-checkbox");

    assert.dom(".watched-word").hasText("​ hello → greeting");

    await click(".show-words-checkbox");

    assert.dom(".watched-word").doesNotExist();
  });
});

acceptance("Admin - Watched Words - Emoji Replacement", function (needs) {
  needs.user();
  needs.site({
    watched_words_replace: {
      "(?:\\W|^)(betis)(?=\\W|$)": {
        replacement: ":poop:",
        case_sensitive: false,
      },
    },
  });

  test("emoji renders successfully after replacement", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("button.reply-to-post");
    await fillIn(".d-editor-input", "betis betis betis");

    const emojis = [
      ...document.querySelector(".d-editor-preview p").children,
    ].filter((child) => child.nodeName === "IMG");

    assert.strictEqual(emojis.length, 3, "three emojis have been rendered");
    assert.true(
      emojis.every((emoji) => emoji.title === ":poop:"),
      "all emojis are :poop:"
    );
  });
});

acceptance("Admin - Watched Words - Bad regular expressions", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.get("/admin/customize/watched_words.json", () => {
      return helper.response({
        actions: ["block", "censor", "require_approval", "flag", "replace"],
        words: [
          {
            id: 1,
            word: "[.*",
            regexp: "[.*",
            action: "block",
          },
        ],
        compiled_regular_expressions: {
          block: null,
          censor: null,
          require_approval: null,
          flag: null,
          replace: null,
        },
      });
    });
  });

  // parity: watched-words.invalid-regex
  test("shows an error message if regex is invalid", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");
    assert.dom(".admin-watched-words .alert-error").exists({ count: 1 });
  });
});

acceptance(
  "Admin - Watched Words - Mixed valid and invalid regex",
  function (needs) {
    needs.user();
    needs.pretender((server, helper) => {
      server.get("/admin/customize/watched_words.json", () => {
        return helper.response({
          actions: ["block", "censor", "require_approval", "flag", "replace"],
          words: [
            {
              id: 1,
              word: "Hi",
              regexp: "(\\W|^)(Hi)(?=\\W|$)",
              replacement: "hello",
              action: "replace",
            },
            {
              id: 2,
              word: "test[[",
              regexp: "(test[[)",
              replacement: "broken",
              action: "replace",
            },
            {
              id: 3,
              word: "bye",
              regexp: "(\\W|^)(bye)(?=\\W|$)",
              replacement: "goodbye",
              action: "replace",
            },
          ],
          compiled_regular_expressions: {
            block: [],
            censor: [],
            require_approval: [],
            flag: [],
            replace: [],
          },
        });
      });
    });

    test("test modal works with replace action when invalid regex present", async function (assert) {
      await visit("/admin/customize/watched_words/action/replace");
      await click(".watched-word-test");
      await fillIn(".d-modal__body textarea", "Hi there, bye!");

      assert
        .dom(".d-modal__body ul li")
        .exists(
          { count: 2 },
          "Should find matches for both valid words 'Hi' and 'bye'"
        );
    });
  }
);

acceptance(
  "Admin - Watched Words - Block action with invalid compiled expression",
  function (needs) {
    needs.user();
    needs.pretender((server, helper) => {
      server.get("/admin/customize/watched_words.json", () => {
        return helper.response({
          actions: ["block", "censor", "require_approval", "flag", "replace"],
          words: [
            {
              id: 1,
              word: "foo",
              regexp: "(\\W|^)(foo)(?=\\W|$)",
              action: "block",
            },
            {
              id: 2,
              word: "test[[",
              regexp: "(test[[)",
              action: "block",
            },
            {
              id: 3,
              word: "bar",
              regexp: "(\\W|^)(bar)(?=\\W|$)",
              action: "block",
            },
          ],
          compiled_regular_expressions: {
            // Simulate a broken compiled expression that includes valid and invalid regexes
            block: [
              {
                "(\\W|^)(foo|test[[|bar)(?=\\W|$)": { case_sensitive: false },
              },
            ],
            censor: [],
            require_approval: [],
            flag: [],
            replace: [],
          },
        });
      });
    });

    test("shows error for invalid regex on main page", async function (assert) {
      await visit("/admin/customize/watched_words/action/block");

      assert.dom(".admin-watched-words .alert-error").exists({ count: 1 });
      assert
        .dom(".admin-watched-words .alert-error")
        .containsText("test[[", "Shows the invalid word in error message");
      assert
        .dom(".admin-watched-words .alert-error")
        .containsText(
          "Unterminated character class",
          "Shows the error description"
        );
    });

    test("test modal falls back to individual words when compiled expression fails", async function (assert) {
      await visit("/admin/customize/watched_words/action/block");
      await click(".watched-word-test");
      await fillIn(".d-modal__body textarea", "this foo and bar text");

      assert
        .dom(".d-modal__body")
        .doesNotContainText(
          "No matches found",
          "Should find matches via individual word fallback"
        );

      assert
        .dom(".d-modal__body")
        .containsText("Found matches:", "Should show matches");

      assert
        .dom(".d-modal__body ul li")
        .exists({ count: 2 }, "Should find both foo and bar");
    });
  }
);

acceptance("Admin - Watched Words - Unicode flag validation", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.get("/admin/customize/watched_words.json", () => {
      return helper.response({
        actions: ["block", "censor", "require_approval", "flag", "replace"],
        words: [
          {
            id: 1,
            word: "pattern1",
            regexp: "(pattern[[nested]])",
            action: "block",
          },
          {
            id: 2,
            word: "pattern2",
            regexp: "(test{incomplete)",
            action: "block",
          },
        ],
        compiled_regular_expressions: {
          block: [],
          censor: [],
          require_approval: [],
          flag: [],
          replace: [],
        },
      });
    });
  });

  test("detects invalid patterns with unicode flag validation", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    assert
      .dom(".admin-watched-words .alert-error ul li")
      .exists(
        { count: 2 },
        "Shows errors for both patterns with unicode validation"
      );

    assert
      .dom(".admin-watched-words .alert-error")
      .containsText("pattern1", "Shows first invalid pattern");

    assert
      .dom(".admin-watched-words .alert-error")
      .containsText("pattern2", "Shows second invalid pattern");

    assert
      .dom(".admin-watched-words .alert-error")
      .containsText(
        "Lone quantifier brackets",
        "Shows error for nested brackets"
      );

    assert
      .dom(".admin-watched-words .alert-error")
      .containsText(
        "Incomplete quantifier",
        "Shows error for incomplete quantifier"
      );
  });
});

acceptance("Admin - Watched Words - Regular expressions", function (needs) {
  needs.user();
  needs.settings({ watched_words_regular_expressions: true });

  // parity: watched-words.pbc.regex-warning-link
  test("warns that words are regular expressions and links to the setting", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    assert
      .dom(
        ".admin-watched-words a[href='/admin/site_settings/category/all_results?filter=watched%20words%20regular%20expressions%20']"
      )
      .exists("links to the regular expressions setting");
  });
});

acceptance("Admin - Watched Words - Mobile", function (needs) {
  needs.user({ admin: true });

  // parity: watched-words.mobile-menu
  test("the actions are in a menu", async function (assert) {
    sinon
      .stub(this.owner.lookup("service:capabilities"), "viewport")
      .value({ sm: false });
    await visit("/admin/customize/watched_words/action/block");
    await click(".menu-toggle");
    await click("[data-identifier='admin-watched-words-action-nav'] .flag a");

    assert.strictEqual(
      currentURL(),
      "/admin/customize/watched_words/action/flag"
    );
    assert
      .dom("[data-identifier='admin-watched-words-action-nav']")
      .doesNotExist();
  });
});
