import { tracked } from "@glimmer/tracking";
import { trustHTML } from "@ember/template";
import {
  click,
  fillIn,
  find,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import {
  acceptCompletion,
  currentCompletions,
  startCompletion,
} from "@codemirror/autocomplete";
import { undo } from "@codemirror/commands";
import { language as activeLanguage } from "@codemirror/language";
import { forceLinting, forEachDiagnostic, linter } from "@codemirror/lint";
import { EditorSelection, EditorState } from "@codemirror/state";
import { EditorView } from "@codemirror/view";
import { module, test } from "qunit";
import sinon from "sinon";
import CodeEditor from "discourse/components/code-editor";
import {
  loadCodeEditorLanguage,
  registerCodeEditorLanguage,
} from "discourse/lib/code-editor-languages";
import loadCodemirror, {
  overrideCodemirrorImportForTesting,
} from "discourse/lib/load-codemirror";
import { capabilities } from "discourse/services/capabilities";
import { codeEditorView } from "discourse/tests/helpers/code-editor-helper";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { dragPointer } from "discourse/tests/helpers/ui-kit/pointer-gesture-helper";
import DModal from "discourse/ui-kit/d-modal";
import I18n, { i18n } from "discourse-i18n";

// The editor binds to whichever modifier the platform uses for its commands.
function pressWithModifier(element, key) {
  const modifier = capabilities.isApple ? "metaKey" : "ctrlKey";

  element.dispatchEvent(
    new KeyboardEvent("keydown", {
      key,
      [modifier]: true,
      bubbles: true,
      cancelable: true,
    })
  );
}

async function openCompletions(view) {
  view.dispatch({ selection: { anchor: view.state.doc.length } });
  startCompletion(view);
  await waitFor(".cm-tooltip-autocomplete li");
}

function completionLabels() {
  return [
    ...document.querySelectorAll(
      ".cm-tooltip-autocomplete .cm-completionLabel"
    ),
  ].map((label) => label.textContent.trim());
}

function highlightedTokens() {
  return [...document.querySelectorAll(".cm-content span[class]")].map((span) =>
    span.textContent.trim()
  );
}

function withTranslations(overrides, callback) {
  const translations = I18n.translations[I18n.locale].js.code_editor;
  const originals = overrides.map(([path]) => [
    path,
    path.reduce((o, k) => o[k], translations),
  ]);
  const set = (path, value) => {
    const parent = path.slice(0, -1).reduce((o, k) => o[k], translations);
    parent[path.at(-1)] = value;
  };
  overrides.forEach(([path, value]) => set(path, value));
  return Promise.resolve(callback()).finally(() =>
    originals.forEach(([path, value]) => set(path, value))
  );
}

module("Integration | Component | code-editor", function (hooks) {
  setupRenderingTest(hooks);

  test("renders plain text when no language matches", async function (assert) {
    await render(
      <template><CodeEditor @language="klingon" @value="select 1" /></template>
    );
    await waitFor(".cm-editor");

    assert.dom(".cm-content").hasText("select 1");
    assert.deepEqual(highlightedTokens(), [], "nothing is tokenized");
  });

  test("highlights by the language shortcut, following changes to it", async function (assert) {
    const language = tracked("sql");

    await render(
      <template>
        <CodeEditor @language={{language.value}} @value="select 1" />
      </template>
    );
    await waitFor(".cm-content span[class]");

    assert.true(highlightedTokens().includes("select"));
    const before = highlightedTokens();

    language.value = "yaml";
    await settled();
    await waitUntil(
      () => JSON.stringify(highlightedTokens()) !== JSON.stringify(before)
    );

    assert.false(highlightedTokens().includes("select"), "re-tokenized");
  });

  test("highlights Liquid tags and the HTML around them", async function (assert) {
    const value = "<p>{% if site %}{{ site.title }}{% endif %}</p>";

    await render(
      <template><CodeEditor @language="liquid" @value={{value}} /></template>
    );
    await waitFor(".cm-content span[class]");

    const tokens = highlightedTokens();
    assert.true(tokens.includes("if"), "the Liquid tag");
    assert.true(tokens.includes("endif"), "its closing tag");
    assert.true(tokens.includes("p"), "the surrounding HTML");
  });

  test("leaves the text around Liquid tags alone on a text base", async function (assert) {
    const languageOptions = { base: "text" };
    const value = "<p>{{ site.title }}</p>";

    await render(
      <template>
        <CodeEditor
          @language="liquid"
          @languageOptions={{languageOptions}}
          @value={{value}}
        />
      </template>
    );
    await waitFor(".cm-content span[class]");

    const tokens = highlightedTokens();
    assert.true(tokens.includes("site"), "the Liquid output");
    assert.false(tokens.includes("p"), "no markup");
  });

  test("completes the paths of the render context it is given", async function (assert) {
    const languageOptions = { scope: { site: { title: "Example" } } };
    const value = "{{ si";

    await render(
      <template>
        <CodeEditor
          @language="liquid"
          @languageOptions={{languageOptions}}
          @value={{value}}
        />
      </template>
    );
    await waitFor(".cm-content span[class]");
    const view = codeEditorView();
    await openCompletions(view);

    assert.deepEqual(completionLabels(), ["site"]);

    // Picking is ignored for a moment after the list opens.
    await waitUntil(() => acceptCompletion(view));
    await waitUntil(() => completionLabels().includes("title"));

    assert.strictEqual(
      view.state.doc.toString(),
      "{{ site.",
      "an object is picked with its dot"
    );
    assert.deepEqual(completionLabels(), ["title"], "and opens its properties");
  });

  test("localizes the editor's UI", async function (assert) {
    await withTranslations(
      [
        [["search", "find"], "Buscar"],
        [["completions"], "Sugerencias"],
        [["fold", "fold_line"], "Plegar"],
      ],
      async () => {
        await render(<template><CodeEditor @value="one" /></template>);
        const view = codeEditorView();

        pressWithModifier(find(".cm-content"), "f");
        await waitFor(".cm-search");

        assert
          .dom('.cm-search input[name="search"]')
          .hasAttribute("aria-label", "Buscar");
        assert.strictEqual(view.state.phrase("Completions"), "Sugerencias");
        assert.strictEqual(view.state.phrase("Fold line"), "Plegar");
        assert.strictEqual(
          view.state.phrase("replaced $ matches", 3),
          "Replaced matches: 3",
          "arguments are substituted"
        );
      }
    );
  });

  test("Escape closes what the editor owns before leaving it", async function (assert) {
    const seen = [];
    const spy = (event) => event.key === "Escape" && seen.push(event);
    document.documentElement.addEventListener("keydown", spy, {
      capture: true,
    });

    try {
      await render(<template><CodeEditor @value="one" /></template>);
      const view = codeEditorView();
      view.focus();
      pressWithModifier(find(".cm-content"), "f");
      await waitFor(".cm-search");

      await triggerKeyEvent(".cm-content", "keydown", "Escape");
      assert.dom(".cm-search").doesNotExist("the first Escape closes search");
      assert.true(view.hasFocus, "without leaving the editor");

      await triggerKeyEvent(".cm-content", "keydown", "Escape");
      assert.dom(".cm-editor").isFocused("the next leaves the text");
      assert
        .dom(".cm-content")
        .hasAttribute("tabindex", "-1", "so Tab moves past the editor");
      assert.strictEqual(seen.length, 0, "neither reaches the document");

      find(".cm-editor").dispatchEvent(new FocusEvent("focusout"));
      assert
        .dom(".cm-content")
        .hasAttribute("tabindex", "-1", "a window switch keeps it out");

      await triggerKeyEvent(".cm-editor", "keydown", "Escape");
      assert.strictEqual(seen.length, 1, "a third belongs to the page");

      view.focus();
      assert
        .dom(".cm-content")
        .doesNotHaveAttribute("tabindex", "coming back restores the tab order");
    } finally {
      document.documentElement.removeEventListener("keydown", spy, {
        capture: true,
      });
    }
  });

  test("Escape keeps focus inside a surrounding dialog", async function (assert) {
    const closeModal = sinon.spy();
    await render(
      <template>
        <DModal @closeModal={{closeModal}} @inline={{true}} @title="test">
          <CodeEditor @value="one" />
          <button type="button">After</button>
        </DModal>
      </template>
    );
    await waitFor(".cm-editor");
    codeEditorView().focus();

    await triggerKeyEvent(".cm-content", "keydown", "Escape");
    assert.dom(".cm-editor").isFocused();
    assert.false(closeModal.called, "the dialog stays open");

    const tab = new KeyboardEvent("keydown", {
      key: "Tab",
      bubbles: true,
      cancelable: true,
    });
    find(".cm-editor").dispatchEvent(tab);
    assert.false(tab.defaultPrevented, "Tab can move on");

    await triggerKeyEvent(".cm-editor", "keydown", "Escape");
    assert.true(closeModal.called, "the next Escape closes the dialog");
  });

  test("Escape leaves the bare editor even with a selection", async function (assert) {
    const Editor = await loadCodemirror();
    await render(<template><Editor @value="one two" /></template>);
    const view = codeEditorView(".codemirror-editor");

    view.focus();
    view.dispatch({ selection: { anchor: 0, head: 3 } });
    await triggerKeyEvent(".cm-content", "keydown", "Escape");

    assert.dom(".cm-content").isNotFocused();
  });

  test("turns on code-editing behaviour", async function (assert) {
    await render(<template><CodeEditor @value="" /></template>);
    const view = codeEditorView();

    view.state
      .facet(EditorView.inputHandler)
      .some((handler) => handler(view, 0, 0, "(", () => null));
    assert.strictEqual(view.state.doc.toString(), "()", "brackets pair");
    await triggerKeyEvent(".cm-content", "keydown", "Backspace");
    assert.strictEqual(view.state.doc.toString(), "", "and unpair");

    view.dispatch({
      changes: { from: 0, insert: "(one) two one" },
      selection: { anchor: 0 },
    });
    await waitFor(".cm-matchingBracket");
    assert.dom(".cm-matchingBracket").exists({ count: 2 }, "brackets match");

    view.dispatch({ selection: { anchor: 1, head: 4 } });
    await waitFor(".cm-selectionMatch");
    assert.dom(".cm-selectionMatch").hasText("one", "selection matches show");

    view.dispatch({
      selection: EditorSelection.create([
        EditorSelection.cursor(0),
        EditorSelection.cursor(6),
      ]),
    });
    view.dispatch(view.state.replaceSelection("x"));
    assert.strictEqual(
      view.state.doc.toString(),
      "x(one) xtwo one",
      "several cursors edit at once"
    );
    view.focus();
    await triggerKeyEvent(".cm-content", "keydown", "Escape");
    assert.strictEqual(
      view.state.selection.ranges.length,
      1,
      "and Escape collapses them to one"
    );
    view.dispatch({ selection: { anchor: 1, head: 4 } });
    await triggerKeyEvent(".cm-content", "keydown", "Escape");
    assert.true(view.state.selection.main.empty, "and a selection to a cursor");

    assert.dom(".cm-activeLine").exists("the active line is marked");
    assert
      .dom(".cm-gutter:last-of-type")
      .hasClass("cm-foldGutter", "the fold gutter follows the line numbers");
  });

  test("re-indents and folds blocks of the language", async function (assert) {
    const value = "if (a) {\n  b;\n  ";
    await render(
      <template>
        <CodeEditor @language="javascript" @value={{value}} />
      </template>
    );
    await waitFor(".cm-content span[class]");
    const view = codeEditorView();

    const end = view.state.doc.length;
    view.dispatch({
      changes: { from: end, insert: "}" },
      selection: { anchor: end + 1 },
      userEvent: "input.type",
    });
    assert.strictEqual(view.state.doc.toString(), "if (a) {\n  b;\n}");

    // The gutter's first element is a hidden spacer, not a line marker.
    const marker =
      '.cm-foldGutter .cm-gutterElement:not([style*="visibility"]) [title]';
    await waitFor(marker);
    await click(marker);

    assert.dom(".cm-foldPlaceholder").exists();
    assert.dom(".cm-line").exists({ count: 1 }, "the block collapses");
  });

  test("leaves the bare editor without code-editing behaviour", async function (assert) {
    const Editor = await loadCodemirror();
    await render(<template><Editor @value="(one)" /></template>);
    const view = codeEditorView(".codemirror-editor");

    view.dispatch({ selection: { anchor: 0 } });
    await settled();

    assert.dom(".cm-matchingBracket").doesNotExist();
    assert.dom(".cm-foldGutter").doesNotExist();
    assert.dom(".cm-activeLine").doesNotExist();
    assert.false(view.state.facet(EditorState.allowMultipleSelections));
  });

  test("finds and replaces text inside the editor", async function (assert) {
    await render(<template><CodeEditor @value="one two one" /></template>);
    pressWithModifier(find(".cm-content"), "f");
    await waitFor(".cm-search");
    await fillIn('.cm-search input[name="search"]', "one");
    await fillIn('.cm-search input[name="replace"]', "three");
    await click('.cm-search button[name="replaceAll"]');

    assert.dom(".cm-content").hasText("three two three");
  });

  test("indents and outdents with Tab", async function (assert) {
    await render(<template><CodeEditor @value="one" /></template>);
    const view = codeEditorView();

    await triggerKeyEvent(".cm-content", "keydown", "Tab");
    assert.strictEqual(view.state.doc.toString(), "  one");

    await triggerKeyEvent(".cm-content", "keydown", "Tab", { shiftKey: true });
    assert.strictEqual(view.state.doc.toString(), "one");
  });

  test("reports edits and focus through its callbacks", async function (assert) {
    const events = [];
    const onChange = (value) => events.push(`change:${value}`);
    const onFocusIn = () => events.push("in");
    const onFocusOut = () => events.push("out");

    await render(
      <template>
        <CodeEditor
          @onChange={{onChange}}
          @onFocusIn={{onFocusIn}}
          @onFocusOut={{onFocusOut}}
          @value=""
        />
      </template>
    );
    const view = codeEditorView();

    view.dispatch({ changes: { from: 0, insert: "typed" } });
    view.focus();
    await waitUntil(() => events.includes("in"));
    view.contentDOM.blur();
    await waitUntil(() => events.includes("out"));

    assert.deepEqual(events, ["change:typed", "in", "out"]);
  });

  test("wires the field's accessibility attributes", async function (assert) {
    const invalid = tracked(true);

    await render(
      <template>
        <CodeEditor
          @describedBy="help"
          @inputId="field"
          @invalid={{invalid.value}}
          @value=""
        />
      </template>
    );
    await waitFor(".cm-editor");

    assert.dom(".cm-content").hasAttribute("id", "field");
    assert.dom(".cm-content").hasAttribute("aria-describedby", "help");
    assert.dom(".cm-content").hasAttribute("aria-invalid", "true");

    invalid.value = false;
    await settled();

    assert.dom(".cm-content").doesNotHaveAttribute("aria-invalid");
  });

  test("updates the accessible name when the active file changes", async function (assert) {
    const label = tracked("Styles");
    await render(
      <template><CodeEditor @ariaLabel={{label.value}} /></template>
    );

    assert
      .dom(".cm-content")
      .hasAttribute("aria-label", "Styles", "the editable area has a name");
    label.value = "Script";
    await settled();
    assert
      .dom(".cm-content")
      .hasAttribute("aria-label", "Script", "the name follows the active file");
  });

  test("is named and focused by its label", async function (assert) {
    await render(
      <template>
        <label for="field" id="name">Name</label>
        <CodeEditor @inputId="field" @labelledBy="name" @value="" />
      </template>
    );
    await waitFor(".cm-editor");

    assert.dom(".cm-content").hasAttribute("aria-labelledby", "name");

    await click("label");
    assert.true(codeEditorView().hasFocus);
  });

  test("leaves clicks on controls inside its label alone", async function (assert) {
    await render(
      <template>
        <label for="field">
          Name
          <button type="button">Help</button>
        </label>
        <CodeEditor @inputId="field" @value="" />
      </template>
    );
    await waitFor(".cm-editor");
    // Tooltip triggers are spans with a button role.
    const trigger = document.createElement("span");
    trigger.setAttribute("role", "button");
    find("label").append(trigger);

    await click("label button");
    assert.dom(".cm-content").isNotFocused();

    await click("label [role='button']");
    assert.dom(".cm-content").isNotFocused();
  });

  test("shows an error when the editor fails to load", async function (assert) {
    const failure = new Error("chunk failed");
    overrideCodemirrorImportForTesting(() => Promise.reject(failure));
    const consoleError = sinon.stub(console, "error");

    try {
      await render(<template><CodeEditor @value="" /></template>);

      assert
        .dom(".code-editor__error")
        .hasText(i18n("code_editor.load_failed"));
      assert.dom(".code-editor .spinner").doesNotExist();
      assert.true(consoleError.calledWith(failure), "the cause is logged");
    } finally {
      overrideCodemirrorImportForTesting(null);
    }
  });

  [
    ["fails to load", () => Promise.reject(new Error("chunk failed"))],
    [
      "fails to build",
      async () => ({
        default: () => {
          throw new Error("bad options");
        },
      }),
    ],
    [
      "builds an invalid extension",
      async () => ({ default: () => "not an extension" }),
    ],
  ].forEach(([description, loader]) => {
    test(`stays a plain text editor when its language ${description}`, async function (assert) {
      registerCodeEditorLanguage("broken", loader);
      const language = tracked("sql");
      const consoleError = sinon.stub(console, "error");

      await render(
        <template>
          <CodeEditor @language={{language.value}} @value="select 1" />
        </template>
      );
      await waitFor(".cm-content span[class]");

      language.value = "broken";
      await waitUntil(() => consoleError.called);
      await settled();

      assert.dom(".cm-content").hasText("select 1");
      assert.deepEqual(highlightedTokens(), [], "the old language is dropped");
    });
  });

  test("ignores a superseded language load that fails", async function (assert) {
    let calls = 0;
    registerCodeEditorLanguage("flaky", () => {
      calls++;
      if (calls === 1) {
        return new Promise((resolve, reject) =>
          setTimeout(() => reject(new Error("stale")), 100)
        );
      }
      return loadCodeEditorLanguage("sql").then((builder) => ({
        default: builder,
      }));
    });
    const options = tracked({}, {});
    const consoleError = sinon.stub(console, "error");

    const rendered = render(
      <template>
        <CodeEditor
          @language="flaky"
          @languageOptions={{options.value}}
          @value="select 1"
        />
      </template>
    );
    await waitFor(".cm-content");
    options.value = { schema: {} };
    await rendered;

    assert.true(consoleError.called, "the stale load failed");
    assert.true(highlightedTokens().includes("select"));
  });

  test("disabled rejects edits but keeps the document focusable", async function (assert) {
    const disabled = tracked(true);

    await render(
      <template>
        <CodeEditor @disabled={{disabled.value}} @value="fixed" />
      </template>
    );
    const view = codeEditorView();

    assert.true(view.state.readOnly);
    view.focus();
    assert.true(view.hasFocus, "it can still be read and copied");

    disabled.value = false;
    await settled();

    assert.false(view.state.readOnly);
  });

  test("binds save and submit to their shortcuts", async function (assert) {
    const calls = [];
    const save = () => calls.push("save");
    const submit = () => calls.push("submit");

    await render(
      <template>
        <CodeEditor @onSave={{save}} @onSubmit={{submit}} @value="one" />
      </template>
    );
    await waitFor(".cm-editor");

    pressWithModifier(find(".cm-content"), "s");
    pressWithModifier(find(".cm-content"), "Enter");
    await settled();

    assert.deepEqual(calls, ["save", "submit"]);
    assert.strictEqual(
      codeEditorView().state.doc.toString(),
      "one",
      "submit does not insert a newline"
    );
  });

  test("honours the layout arguments", async function (assert) {
    await render(
      <template>
        <CodeEditor
          @autofocus={{true}}
          @lineNumbers={{false}}
          @lineWrapping={{true}}
          @value="one"
        />
      </template>
    );
    await waitFor(".cm-editor");

    assert.true(codeEditorView().hasFocus, "autofocus");
    assert.dom(".cm-lineNumbers").doesNotExist("no line numbers");
    assert.dom(".cm-lineWrapping").exists("wrapping");
  });

  test("adds a caller's raw extensions", async function (assert) {
    const extensions = ({ cmView }) => [
      cmView.EditorView.editorAttributes.of({ "data-custom": "yes" }),
    ];

    await render(
      <template><CodeEditor @extensions={{extensions}} @value="" /></template>
    );
    await waitFor(".cm-editor");

    assert.dom(".cm-editor").hasAttribute("data-custom", "yes");
  });

  test("a value replaced from outside cannot be undone into the old document", async function (assert) {
    const editorValue = tracked("one");
    const onChange = (newValue) => (editorValue.value = newValue);

    await render(
      <template>
        <CodeEditor @onChange={{onChange}} @value={{editorValue.value}} />
      </template>
    );
    const view = codeEditorView();
    view.dispatch({ changes: { from: 3, insert: " typed" } });
    await settled();

    editorValue.value = "two";
    await settled();
    undo(view);
    await settled();

    assert.strictEqual(view.state.doc.toString(), "two");
    assert.strictEqual(editorValue.value, "two");
  });

  test("picks up language options that change after the editor is built", async function (assert) {
    const languageOptions = tracked({ schema: {} });

    await render(
      <template>
        <CodeEditor
          @language="sql"
          @languageOptions={{languageOptions.value}}
          @value="SELECT badges."
        />
      </template>
    );
    await waitFor(".cm-content span[class]");

    languageOptions.value = { schema: { badges: ["allow_title"] } };
    await settled();
    await openCompletions(codeEditorView());

    assert.true(completionLabels().includes("allow_title"));
  });

  test("loads a new language once when its options change with it", async function (assert) {
    const language = tracked("sql");
    const options = tracked({ schema: {} });
    const builder = sinon.stub().returns([]);
    const loader = sinon.stub().resolves({ default: builder });
    registerCodeEditorLanguage("rules", loader);

    await render(
      <template>
        <CodeEditor
          @language={{language.value}}
          @languageOptions={{options.value}}
          @value="SELECT 1"
        />
      </template>
    );
    await waitFor(".cm-content span[class]");

    language.value = "rules";
    options.value = { keywords: ["allow"] };
    await settled();

    assert.deepEqual(
      builder.firstCall.args[1],
      options.value,
      "uses the new options"
    );
    assert.true(loader.calledOnce, "the editor requests the language once");
  });

  test("treats null options as omitted for registered languages", async function (assert) {
    const builder = sinon.stub().returns([]);
    registerCodeEditorLanguage("rules", async () => ({ default: builder }));

    await render(
      <template>
        <CodeEditor @language="rules" @languageOptions={{null}} />
      </template>
    );

    assert.true(
      builder.calledWith(sinon.match.object, undefined),
      "the builder receives undefined"
    );
  });

  test("accepts null language options", async function (assert) {
    await render(
      <template>
        <CodeEditor
          @language="sql"
          @languageOptions={{null}}
          @value="select 1"
        />
      </template>
    );
    await waitFor(".cm-content span[class]");

    assert.true(highlightedTokens().includes("select"));
  });

  test("offers the completions a caller lists, beside the language's own", async function (assert) {
    const languageOptions = { schema: { badges: ["allow_title"] } };
    const completions = ["b_custom"];

    await render(
      <template>
        <CodeEditor
          @completions={{completions}}
          @language="sql"
          @languageOptions={{languageOptions}}
          @value="SELECT b"
        />
      </template>
    );
    await waitFor(".cm-content span[class]");
    const view = codeEditorView();
    await openCompletions(view);

    const labels = currentCompletions(view.state).map((c) => c.label);
    assert.true(labels.includes("badges"), "the language's own");
    assert.true(labels.includes("b_custom"), "and the caller's");
  });

  test("JSON lint locates syntax errors and coexists with caller warnings", async function (assert) {
    const value = tracked('{\n"ok": 1,\n"bad": nope\n}');
    const warnings = tracked([{ line: 2, message: "Check this value" }]);
    await render(
      <template>
        <CodeEditor
          @language="json"
          @lineWarnings={{warnings.value}}
          @value={{value.value}}
        />
      </template>
    );
    await waitFor(".cm-lintRange-error");
    assert.dom(".cm-lintRange-error").hasText("nope");
    assert.dom(".cm-lintRange-warning").hasText('"ok": 1,');

    warnings.value = [];
    await waitUntil(() => !find(".cm-lintRange-warning"));
    assert.dom(".cm-lintRange-error").hasText("nope");

    value.value = '{\n"ok": 1,\n';
    await waitUntil(() => find(".cm-lintRange-error")?.textContent === ",");
    value.value = "   ";
    await waitUntil(() => !find(".cm-lintRange"));
    assert.dom(".cm-lint-marker").doesNotExist();
  });

  test("JSON lint flags equivalent keys within the same object and clears when switching languages", async function (assert) {
    const language = tracked("json");
    const value = '{"outer":{"name":1},"name":2,"\\u006eame":3}';
    await render(
      <template>
        <CodeEditor @language={{language.value}} @value={{value}} />
      </template>
    );
    await waitFor(".cm-lintRange-warning");
    assert
      .dom(".cm-lintRange-warning")
      .exists({ count: 1 })
      .hasText('"\\u006eame"');
    language.value = "text";
    await waitUntil(() => !find(".cm-lintRange"));
    assert.dom(".cm-lint-marker").doesNotExist();
  });

  test("JSON lint dismisses the duplicate key tooltip when the first key is renamed", async function (assert) {
    const value = '{\n  "name": 1,\n  "name": 2\n}';
    await render(
      <template><CodeEditor @language="json" @value={{value}} /></template>
    );
    await waitFor(".cm-lint-marker-warning");
    await triggerEvent(".cm-lint-marker-warning", "mouseover");
    await waitFor(".cm-tooltip-lint");

    const view = codeEditorView();
    const from = value.indexOf("name");
    view.dispatch({ changes: { from, to: from + 4, insert: "city" } });
    forceLinting(view);
    await waitUntil(() => !find(".cm-lint-marker"));
    assert.dom(".cm-tooltip-lint").doesNotExist();
  });

  test("JSON lint finds duplicate keys beyond the initial viewport", async function (assert) {
    const value =
      "[\n" + '{"item":0},\n'.repeat(18000) + '{"tail":1,"tail":2}\n]';
    await render(
      <template><CodeEditor @language="json" @value={{value}} /></template>
    );
    await waitFor(".cm-editor");
    const view = codeEditorView();
    const expected = value.lastIndexOf('"tail"');
    await waitUntil(
      () => {
        let found = false;
        forEachDiagnostic(view.state, (diagnostic, from) => {
          if (diagnostic.severity === "warning" && from === expected) {
            found = true;
          }
        });
        return found;
      },
      { timeout: 10000 }
    );
    assert.true(view.viewport.to < expected);
  });

  test("marks the lines a caller reports as warnings", async function (assert) {
    const warnings = tracked([{ line: 2, message: "Avoid this" }]);
    const value = ["fine", "suspect", "fine"].join("\n");

    await render(
      <template>
        <CodeEditor @lineWarnings={{warnings.value}} @value={{value}} />
      </template>
    );
    await waitFor(".cm-lintRange");

    assert.dom(".cm-lintRange").exists({ count: 1 }).hasText("suspect");
    assert.dom(".cm-lint-marker").exists({ count: 1 }, "with a gutter icon");

    warnings.value = [];
    await settled();
    await waitUntil(() => !document.querySelector(".cm-lintRange"));

    assert.dom(".cm-lintRange").doesNotExist();
  });

  test("keeps a caller warning on the same text after inserting a line", async function (assert) {
    const warnings = [{ line: 2, message: "Check this" }];
    const value = "ok\nbad\ngood";
    await render(
      <template>
        <CodeEditor @lineWarnings={{warnings}} @value={{value}} />
      </template>
    );
    await waitFor(".cm-lintRange-warning");
    const view = codeEditorView();
    view.dispatch({ changes: { from: 0, insert: "first\n" } });
    forceLinting(view);
    await settled();
    assert.dom(".cm-lintRange-warning").hasText("bad");
  });

  test("applies fresh warnings to the requested line after an insertion", async function (assert) {
    const warnings = tracked([{ line: 2, message: "Check this" }]);
    const value = "one\ntwo";

    await render(
      <template>
        <CodeEditor @lineWarnings={{warnings.value}} @value={{value}} />
      </template>
    );
    await waitFor(".cm-lintRange-warning");
    const view = codeEditorView();
    view.dispatch({ changes: { from: 0, insert: "new\n" } });
    forceLinting(view);
    await settled();
    assert
      .dom(".cm-lintRange-warning")
      .hasText("two", "the warning follows the original text");

    warnings.value = [...warnings.value];
    await settled();
    forceLinting(view);
    await settled();

    assert
      .dom(".cm-lintRange-warning")
      .hasText("one", "fresh results refer to line two");
  });

  test("clears the gutter immediately when the warned line becomes empty", async function (assert) {
    const warnings = tracked([{ line: 2, message: "Check this" }]);
    const value = "ok\nbad";

    await render(
      <template>
        <CodeEditor @lineWarnings={{warnings.value}} @value={{value}} />
      </template>
    );
    await waitFor(".cm-lint-marker-warning");

    const view = codeEditorView();
    const { from, to } = view.state.doc.line(2);
    view.dispatch({ changes: { from, to } });
    warnings.value = [];
    await settled();

    assert
      .dom(".cm-lint-marker-warning")
      .doesNotExist("the gutter clears without waiting for another lint pass");
  });

  test("recovers when an extension filters out a warning update", async function (assert) {
    const warnings = tracked([{ line: 1, message: "Check this" }]);
    const value = "one\ntwo";
    let block = false;
    const extensions = () =>
      EditorState.transactionFilter.of((tr) =>
        block && tr.reconfigured ? [] : tr
      );

    await render(
      <template>
        <CodeEditor
          @extensions={{extensions}}
          @lineWarnings={{warnings.value}}
          @value={{value}}
        />
      </template>
    );
    await waitFor(".cm-lintRange-warning");

    block = true;
    warnings.value = [{ line: 2, message: "Check this" }];
    await settled();
    assert
      .dom(".cm-lintRange-warning")
      .hasText("one", "the filter kept the original warning");

    block = false;
    warnings.value = [...warnings.value];
    await settled();
    assert
      .dom(".cm-lintRange-warning")
      .hasText("two", "the next update applies");
  });

  test("a throwing lint source does not interrupt an external replacement or later edits", async function (assert) {
    const value = tracked("one");
    const onChange = (text) => (value.value = text);
    const failure = new Error("lint failed");
    const errors = [];
    const extensions = () => [
      EditorView.exceptionSink.of((error) => errors.push(error)),
      linter(({ state }) => {
        if (state.doc.toString() === "nope") {
          throw failure;
        }
        return [];
      }),
    ];

    await render(
      <template>
        <CodeEditor
          @extensions={{extensions}}
          @language="json"
          @onChange={{onChange}}
          @value={{value.value}}
        />
      </template>
    );

    value.value = "nope";
    await settled();
    await waitUntil(() => find(".cm-lintRange-error")?.textContent === "nope");
    assert.true(errors.includes(failure));

    codeEditorView().dispatch({ changes: { from: 4, insert: "!" } });
    await settled();
    assert.strictEqual(value.value, "nope!");
  });

  test("clears JSON diagnostics when only lint configuration remains", async function (assert) {
    const language = tracked("json");
    const extensions = () => linter(null, { delay: 50 });
    await render(
      <template>
        <CodeEditor
          @extensions={{extensions}}
          @language={{language.value}}
          @value="nope"
        />
      </template>
    );
    await waitFor(".cm-lintRange-error");
    await triggerEvent(".cm-lint-marker", "mouseover");
    await waitFor(".cm-tooltip-lint");
    language.value = "text";
    await settled();
    assert.dom(".cm-lintRange-error").doesNotExist();
    assert.dom(".cm-lint-marker").doesNotExist();
    assert.dom(".cm-tooltip-lint").doesNotExist();
  });

  test("switching from JSON to text clears JSON errors and refreshes extension warnings", async function (assert) {
    const language = tracked("json");
    const extensions = () =>
      linter(({ state }) => {
        const from = state.facet(activeLanguage)?.name === "json" ? 2 : 9;
        return [
          {
            from,
            to: from + 4,
            severity: "warning",
            message: "Check language",
          },
        ];
      });

    await render(
      <template>
        <CodeEditor
          @extensions={{extensions}}
          @language={{language.value}}
          @value='["json","text",nope]'
        />
      </template>
    );
    await waitFor(".cm-lintRange-error");
    assert.dom(".cm-lintRange-error").hasText("nope");
    assert.dom(".cm-lintRange-warning").hasText("json");

    language.value = "text";
    await waitUntil(
      () => find(".cm-lintRange-warning")?.textContent === "text"
    );
    assert.dom(".cm-lintRange-warning").exists({ count: 1 }).hasText("text");
    assert.dom(".cm-lintRange-error").doesNotExist();
  });

  test("ignores late lint results from the previous language", async function (assert) {
    const language = tracked("json");
    const pending = Promise.withResolvers();
    const extensions = () =>
      linter(({ state }) => {
        if (state.facet(activeLanguage)?.name === "json") {
          return pending.promise;
        }
        return [
          { from: 0, to: 4, severity: "warning", message: "Still active" },
        ];
      });
    await render(
      <template>
        <CodeEditor
          @extensions={{extensions}}
          @language={{language.value}}
          @value="nope"
        />
      </template>
    );
    await waitFor(".cm-lintRange-error");
    language.value = "text";
    await waitFor(".cm-lintRange-warning");
    pending.resolve([]);
    await settled();
    assert.dom(".cm-lintRange-error").doesNotExist();
    assert.dom(".cm-lintRange-warning").hasText("nope");
  });

  test("drops JSON errors even when the remaining linter never finishes", async function (assert) {
    const language = tracked("json");
    const pending = Promise.withResolvers();
    const extensions = () => linter(() => pending.promise);
    await render(
      <template>
        <CodeEditor
          @extensions={{extensions}}
          @language={{language.value}}
          @value="nope"
        />
      </template>
    );
    await waitFor(".cm-lintRange-error");
    language.value = "text";
    await settled();
    assert.dom(".cm-lintRange-error").doesNotExist();
    assert.dom(".cm-lint-marker").doesNotExist();
    pending.resolve([]);
  });

  test("a late lint batch cannot replace a newer result for the same document", async function (assert) {
    const pending = Promise.withResolvers();
    let refreshed = false;
    const extensions = () => [
      linter(
        () =>
          refreshed
            ? [{ from: 0, to: 4, severity: "warning", message: "Duplicate" }]
            : [],
        {
          needsRefresh: (update) => update.selectionSet,
        }
      ),
      linter(() => (refreshed ? [] : pending.promise)),
    ];
    await render(
      <template>
        <CodeEditor @extensions={{extensions}} @value="name" />
      </template>
    );
    await waitFor(".cm-editor");
    const view = codeEditorView();
    forceLinting(view);
    refreshed = true;
    view.dispatch({ selection: { anchor: 1 } });
    forceLinting(view);
    await waitFor(".cm-lintRange-warning");
    pending.resolve([]);
    await settled();
    assert.dom(".cm-lintRange-warning").hasText("name");
  });

  test("keeps extension diagnostics when switching languages", async function (assert) {
    const language = tracked("javascript");
    const extensions = () =>
      linter(() => [
        { from: 0, to: 3, message: "Check this", severity: "warning" },
      ]);
    await render(
      <template>
        <CodeEditor
          @extensions={{extensions}}
          @language={{language.value}}
          @value="let a"
        />
      </template>
    );
    await waitFor(".cm-lintRange-warning");
    const view = codeEditorView();
    await waitUntil(
      () => view.state.facet(activeLanguage)?.name === "javascript"
    );
    language.value = "css";
    await waitUntil(() => view.state.facet(activeLanguage)?.name === "css");
    assert.dom(".cm-lintRange-warning").hasText("let");
  });

  test("keeps line warnings when the value is swapped", async function (assert) {
    const editorValue = tracked("one\ntwo");
    const warnings = [{ line: 1, message: "Avoid this" }];

    await render(
      <template>
        <CodeEditor @lineWarnings={{warnings}} @value={{editorValue.value}} />
      </template>
    );
    await waitFor(".cm-lintRange");

    editorValue.value = "uno\ndos";
    await settled();

    assert.dom(".cm-lintRange").exists({ count: 1 }).hasText("uno");
  });

  test("fills a host that only sets a minimum height", async function (assert) {
    await render(
      <template><CodeEditor style="min-height: 240px" @value="one" /></template>
    );
    await waitFor(".cm-editor");

    assert.true(find(".cm-editor").offsetHeight >= 230);
  });

  test("keeps code left to right inside a right-to-left page", async function (assert) {
    await render(
      <template>
        <div dir="rtl"><CodeEditor @value="one" /></div>
      </template>
    );
    await waitFor(".cm-editor");

    assert.strictEqual(getComputedStyle(find(".cm-content")).direction, "ltr");
  });

  test("renders a placeholder as markup only when it is trusted", async function (assert) {
    const plain = "<b>bold</b>";
    const trusted = trustHTML("<b>bold</b>");

    await render(
      <template>
        <div class="plain"><CodeEditor @placeholder={{plain}} @value="" /></div>
        <div class="trusted"><CodeEditor
            @placeholder={{trusted}}
            @value=""
          /></div>
      </template>
    );
    await waitUntil(
      () => document.querySelectorAll(".cm-placeholder").length === 2
    );

    assert.dom(".plain .cm-placeholder b").doesNotExist();
    assert.dom(".plain .cm-placeholder").hasText("<b>bold</b>");
    assert.dom(".trusted .cm-placeholder b").hasText("bold");
  });

  test("shows a placeholder that arrives after the editor is built", async function (assert) {
    const placeholder = tracked("");

    await render(
      <template>
        <CodeEditor @placeholder={{placeholder.value}} @value="" />
      </template>
    );
    await waitFor(".cm-editor");

    assert.dom(".cm-placeholder").doesNotExist();

    placeholder.value = "Write something";
    await settled();
    await waitFor(".cm-placeholder");

    assert.dom(".cm-placeholder").hasText("Write something");

    placeholder.value = "";
    await settled();
    await waitUntil(() => !document.querySelector(".cm-placeholder"));

    assert.dom(".cm-placeholder").doesNotExist();
  });

  test("resizes from its handle when asked for one", async function (assert) {
    await render(<template><CodeEditor @value="" /></template>);
    await waitFor(".cm-editor");
    assert.dom(".code-editor .grippie").doesNotExist("none by default");

    await render(
      <template>
        <CodeEditor
          style="height: 200px"
          @resizable={{true}}
          @value="SELECT 1"
        />
      </template>
    );
    await waitFor(".cm-editor");

    const editor = find(".code-editor");
    const initialHeight = editor.offsetHeight;
    await dragPointer(find(".code-editor .grippie"), { from: 50, to: 170 });

    assert.strictEqual(editor.offsetHeight, initialHeight + 120);
  });
});
