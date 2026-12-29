import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import TextareaTextManipulation from "discourse/lib/textarea-text-manipulation";
import { i18n } from "discourse-i18n";

module("Unit | Utility | text-area-manipulation", function (hooks) {
  setupTest(hooks);

  test("applySurround - add", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.value = "Hello World";
    textarea.select();
    manipulation.applySurroundSelection("**", "**", "example");

    assert.strictEqual(textarea.value, "**Hello World**");
  });

  test("applySurround - remove", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.value = "**Hello World**";
    textarea.select();
    manipulation.applySurroundSelection("**", "**", "example");

    assert.strictEqual(textarea.value, "Hello World");
  });

  test("applySurround - one side", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.value = "Hello World**";
    textarea.select();
    manipulation.applySurroundSelection("**", "**", "example");
    assert.strictEqual(textarea.value, "**Hello World****");

    textarea.value = "**Hello World";
    textarea.select();
    manipulation.applySurroundSelection("**", "**", "example");
    assert.strictEqual(textarea.value, "****Hello World**");
  });

  test("applyList selects a placeholder without its checklist marker", function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.setSelectionRange(0, 0);
    manipulation.applyList(
      manipulation.getSelected(false, { lineVal: true }),
      "- [ ] ",
      "list_item"
    );

    const example = i18n("composer.list_item");
    assert.strictEqual(textarea.value, `- [ ] ${example}`);
    assert.strictEqual(textarea.selectionStart, 6);
    assert.strictEqual(textarea.selectionEnd, 6 + example.length);
  });

  test("emojiSelected - replaces ASCII partial term", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.value = ":trau";
    textarea.setSelectionRange(textarea.value.length, textarea.value.length);
    manipulation.emojiSelected("disappointed");

    assert.strictEqual(textarea.value, ":disappointed: ");
  });

  test("emojiSelected - replaces a partial term right after an underscore", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.value = "foo_:gri";
    textarea.setSelectionRange(textarea.value.length, textarea.value.length);
    manipulation.emojiSelected("grinning");

    assert.strictEqual(textarea.value, "foo_:grinning: ");
  });

  test("emojiSelected - replaces partial term containing Unicode letters", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.value = ":glücklich";
    textarea.setSelectionRange(textarea.value.length, textarea.value.length);
    manipulation.emojiSelected("smile");

    assert.strictEqual(textarea.value, ":smile: ");
  });

  test("emojiSelected - keeps a single space before following text", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.value = "hi :gri there";
    textarea.setSelectionRange(7, 7);
    manipulation.emojiSelected("grinning");

    assert.strictEqual(textarea.value, "hi :grinning: there");
  });

  test("emojiSelected - appends emoji when no partial term is present", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });

    textarea.value = "hello";
    textarea.setSelectionRange(textarea.value.length, textarea.value.length);
    manipulation.emojiSelected("smile");

    assert.strictEqual(textarea.value, "hello :smile:");
  });

  test("falls back to plain text when rich HTML converts to empty markdown", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    textarea.setSelectionRange(0, 0);

    const manipulation = new TextareaTextManipulation(getOwner(this), {
      eventPrefix: null,
      textarea,
    });
    manipulation.siteSettings.enable_rich_text_paste = true;

    let prevented = false;
    await manipulation.paste({
      target: textarea,
      preventDefault() {
        prevented = true;
      },
      clipboardData: {
        files: [],
        types: ["text/plain", "text/html"],
        getData(type) {
          if (type === "text/plain") {
            return "plain fallback";
          }
          if (type === "text/html") {
            return "<span></span>";
          }
        },
      },
    });

    assert.true(prevented, "native paste is prevented for handled rich paste");
    assert.strictEqual(textarea.value, "plain fallback");
  });

  test("placeholder - restores the upload text after processing", function (assert) {
    this.owner.lookup("service:composer").model = { reply: "" };
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });
    const file = { id: "file-1", name: "notes.txt" };

    try {
      manipulation.placeholder.insert(file);
      const uploading = textarea.value;

      manipulation.placeholder.progress(file);
      assert.notStrictEqual(textarea.value, uploading, "shows processing");

      manipulation.placeholder.progressComplete(file);
      assert.strictEqual(textarea.value, uploading, "restores uploading");
    } finally {
      textarea.remove();
    }
  });

  // A preprocessor can complete a file it never reported progress for, such as
  // the checksum step skipping every file when SubtleCrypto is unavailable.
  test("placeholder - leaves the text alone when processing never started", function (assert) {
    this.owner.lookup("service:composer").model = { reply: "" };
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);
    const manipulation = new TextareaTextManipulation(getOwner(this), {
      textarea,
    });
    const file = { id: "file-1", name: "notes.txt" };

    try {
      textarea.value = "this value is undefined ";
      textarea.setSelectionRange(textarea.value.length, textarea.value.length);
      manipulation.placeholder.insert(file);
      const uploading = textarea.value;

      manipulation.placeholder.progressComplete(file);

      assert.strictEqual(textarea.value, uploading);
    } finally {
      textarea.remove();
    }
  });
});
