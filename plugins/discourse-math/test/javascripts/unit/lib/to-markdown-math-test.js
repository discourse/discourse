import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  getExtensions,
  registerRichEditorExtension,
  resetRichEditorExtensions,
} from "discourse/lib/composer/rich-editor-extensions";
import TextareaTextManipulation from "discourse/lib/textarea-text-manipulation";
import toMarkdown from "discourse/lib/to-markdown";
import mathExtension from "discourse/plugins/discourse-math/lib/rich-editor-extension";

module("Unit | Lib | to-markdown-math", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(async function () {
    await resetRichEditorExtensions();
    if (!getExtensions().includes(mathExtension)) {
      registerRichEditorExtension(mathExtension);
    }
  });

  test("converts inline mathjax to markdown", async function (assert) {
    const html = `<p>Lorem ipsum <span class="math" data-applied-mathjax="true" style="display: none;">E=mc^2</span><span class="math-container inline-math mathjax-math" style=""><mjx-container class="MathJax" jax="SVG"><svg></svg></mjx-container></span> dolor sit amet.</p>`;
    const markdown = `Lorem ipsum $E=mc^2$ dolor sit amet.`;
    assert.strictEqual(await toMarkdown(html), markdown);
  });

  test("converts block mathjax to markdown", async function (assert) {
    const html = `<p>Before</p>
    <div class="math" data-applied-mathjax="true" style="display: none;">
    \\sqrt{(-1)} \\; 2^3 \\; \\sum \\; \\pi
    </div><div class="math-container block-math mathjax-math" style=""><mjx-container class="MathJax" jax="SVG" display="true"><svg></svg></mjx-container></div>
    <p>After</p>`;

    const markdown = `Before

$$
\\sqrt{(-1)} \\; 2^3 \\; \\sum \\; \\pi
$$

After`;

    assert.strictEqual(await toMarkdown(html), markdown);
  });

  test("converts inline clipboard math to markdown", async function (assert) {
    const html = String.raw`<p>The eigenvalues are <span><span data-math-source="E_n=\hbar\omega(n+\frac12)" data-math-display="false">\(E_n=\hbar\omega(n+\frac12)\)</span></span>.</p>`;

    const markdown = String.raw`The eigenvalues are $E_n=\hbar\omega(n+\frac12)$.`;

    assert.strictEqual(await toMarkdown(html), markdown);
  });

  test("converts block clipboard math to markdown", async function (assert) {
    const html = String.raw`<p>The Hamiltonian is</p>
    <div><span data-math-source="\hat H=\hbar\omega\left(\hat a^\dagger\hat a+\frac12\right)." data-math-display="true">\[
\hat H=\hbar\omega\left(\hat a^\dagger\hat a+\frac12\right).
\]</span></div>
    <p>After.</p>`;

    const markdown = String.raw`The Hamiltonian is

$$
\hat H=\hbar\omega\left(\hat a^\dagger\hat a+\frac12\right).
$$

After.`;

    assert.strictEqual(await toMarkdown(html), markdown);
  });

  test("preserves multiline clipboard math and HTML entities", async function (assert) {
    const html = String.raw`<div><span data-math-source="\begin{aligned}
a &amp;= b \\
c &amp;= d
\end{aligned}" data-math-display="true">Rendered equation</span></div>`;

    const markdown = String.raw`$$
\begin{aligned}
a &= b \\
c &= d
\end{aligned}
$$`;

    assert.strictEqual(await toMarkdown(html), markdown);
  });

  test("prefers mathematical clipboard HTML over longer plain text", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);

    const manipulation = new TextareaTextManipulation(this.owner, {
      textarea,
      eventPrefix: null,
    });

    manipulation.siteSettings.enable_rich_text_paste = true;

    const html = String.raw`<p>The energy is <span data-math-source="E_n=\hbar\omega(n+\frac12)" data-math-display="false">\(E_n=\hbar\omega(n+\frac12)\)</span>.</p>`;

    const plainText = String.raw`The energy is \\(E_n=\hbar\omega(n+\frac12)\\).`;
    const markdown = String.raw`The energy is $E_n=\hbar\omega(n+\frac12)$.`;

    assert.true(plainText.length > markdown.length);

    try {
      await manipulation.paste({
        target: textarea,
        preventDefault() {},
        clipboardData: {
          files: [],
          types: ["text/plain", "text/html"],
          getData(type) {
            return type === "text/html" ? html : plainText;
          },
        },
      });

      assert.strictEqual(textarea.value, markdown);
    } finally {
      textarea.remove();
    }
  });

  test("can safely undo a preferred mathematical HTML paste", async function (assert) {
    const textarea = document.createElement("textarea");
    document.body.appendChild(textarea);

    const manipulation = new TextareaTextManipulation(this.owner, {
      textarea,
      eventPrefix: null,
    });

    manipulation.siteSettings.enable_rich_text_paste = true;

    const composer = this.owner.lookup("service:composer");
    const previousModel = composer.model;

    const before = "$x$ before ";
    const after = " after";
    const html = String.raw`<p><span data-math-source="x" data-math-display="false">\(x\)</span></p>`;
    const plainText = String.raw`\\(x\\)`;

    const paste = async () => {
      textarea.value = before + after;
      textarea.setSelectionRange(before.length, before.length);

      await manipulation.paste({
        target: textarea,
        preventDefault() {},
        clipboardData: {
          files: [],
          types: ["text/plain", "text/html"],
          getData(type) {
            return type === "text/html" ? html : plainText;
          },
        },
      });

      composer.model.reply = textarea.value;
    };

    try {
      composer.model = { reply: "" };
      composer.registerEditor(manipulation);

      await paste();

      assert.strictEqual(textarea.value, before + "$x$" + after);
      assert.true(composer.canUndoPreferredHtmlPaste);

      composer.undoPreferredHtmlPaste();

      assert.strictEqual(
        textarea.value,
        before + plainText + after,
        "restores the exact pasted range, not an earlier matching expression"
      );

      assert.false(composer.canUndoPreferredHtmlPaste);

      await paste();

      textarea.value += " edited";
      textarea.dispatchEvent(new InputEvent("input", { bubbles: true }));
      composer.model.reply = textarea.value;

      assert.false(composer.canUndoPreferredHtmlPaste);

      manipulation.undoPreferredHtmlPaste();

      assert.strictEqual(
        textarea.value,
        before + "$x$" + after + " edited",
        "does not overwrite subsequent edits"
      );

      await paste();

      composer.model = { reply: textarea.value };

      assert.false(composer.canUndoPreferredHtmlPaste);

      manipulation.undoPreferredHtmlPaste();

      assert.strictEqual(
        textarea.value,
        before + "$x$" + after,
        "does not modify a different draft"
      );
    } finally {
      composer.unregisterEditor(manipulation);
      composer.model = previousModel;
      textarea.remove();
    }
  });
});
