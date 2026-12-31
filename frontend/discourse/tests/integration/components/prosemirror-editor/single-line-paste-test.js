import { settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { setupRichEditor } from "discourse/tests/helpers/rich-editor-helper";

module(
  "Integration | Component | prosemirror-editor - single line paste extension",
  function (hooks) {
    setupRenderingTest(hooks);

    const lineBreaks = "&#10;&#10;[wrap]";

    Object.entries({
      "a link URL": [
        `<a href="https://example.com/${lineBreaks}">Example</a>`,
        "[Example](https://example.com/[wrap])",
      ],
      "an image URL": [
        `<img src="https://example.com/${lineBreaks}" alt="Example">`,
        "![Example](https://example.com/[wrap])",
      ],
      "an emoji code": [
        `<img class="emoji" alt=":smile${lineBreaks}:" src="/images/emoji/twitter/smile.png">`,
        ":smile [wrap]:",
      ],
      "a mention": [
        `<a class="mention" data-name="sam${lineBreaks}">@sam</a>`,
        "@sam [wrap]",
      ],
      "a wrap attribute": [
        `<div class="d-wrap" data-wrap="name" data-key="value${lineBreaks}"><p>Text</p></div>`,
        '[wrap=name key="value [wrap]"]\nText\n\n[/wrap]',
      ],
    }).forEach(([name, [html, markdown]]) => {
      test(`removes line breaks from ${name}`, async function (assert) {
        const [editor] = await setupRichEditor(assert, "");
        editor.view.pasteHTML(html);
        await settled();

        assert.strictEqual(editor.value.trim(), markdown);
      });
    });
  }
);
