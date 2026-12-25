---
title: Edit code with CodeEditor
short_title: Code editor
id: code-editor
---

<div data-theme-toc="true"> </div>

`CodeEditor` is Discourse's component for editing source code and templates. It loads
CodeMirror 6 on demand and provides undo and redo, search and replace, indentation and
line numbers. Choose a language for syntax highlighting and completions, or leave it out
for plain text.

In a form, start with [FormKit's code field](22-form-kit.md#code). It connects the editor to
the field's value, label and errors, and adds a resize handle. Pass the language as `@lang`
on `field.Control`. Use `CodeEditor` directly when you need to configure the language, mark
lines or handle keyboard shortcuts.

The argument reference is `CodeEditorSignature` in
`frontend/discourse/app/components/code-editor.gts`. The types for adding languages and
extensions are in `frontend/discourse/app/lib/code-editor-languages.ts`.

If you're updating a theme or plugin that uses `AceEditor`, see [Moving from Ace](#moving-from-ace).

## Getting started

This component takes a translated `@label` and keeps a JSON draft in `this.source`.

```gjs
import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { uniqueId } from "@ember/helper";
import { action } from "@ember/object";
import CodeEditor from "discourse/components/code-editor";

export default class JsonDraft extends Component {
  @tracked source = "{}";

  @action
  updateSource(value) {
    this.source = value;
  }

  <template>
    {{#let (uniqueId) (uniqueId) as |inputId labelId|}}
      <label for={{inputId}} id={{labelId}}>{{@label}}</label>
      <CodeEditor
        @inputId={{inputId}}
        @labelledBy={{labelId}}
        @language="json"
        @onChange={{this.updateSource}}
        @value={{this.source}}
      />
    {{/let}}
  </template>
}
```

`@onChange` receives the whole document as a string on every edit. Store that string as
`@value`, even while the JSON is incomplete. If you need to debounce a preview or a save,
debounce that work and keep the draft up to date.

When you pass a `@value` that differs from the editor's current text, the editor replaces
the document and clears its undo history without calling `@onChange`. Formatting the JSON
on every keystroke can therefore keep resetting undo.

If you switch files and both contain the same text, the editor keeps its undo history.
Undo could then bring back an earlier edit from the previous file. To start with an
empty undo history, render a new `CodeEditor` when the file changes.

## Labels and errors

Give the editable area an accessible name. An ordinary `id` or `aria-label` on `CodeEditor`
goes on the wrapper.

- With a visible label, pass the label's id as `@labelledBy`. Match `@inputId` to the
  label's `for` attribute so clicking the label focuses the editor, as in
  [Getting started](#getting-started).
- Without a visible label, pass translated text as `@ariaLabel`. For example, the theme
  editor uses `@ariaLabel={{this.currentField.translatedName}}` so the name follows the
  active file.

Pass the ids of help or error messages as a space-separated string in `@describedBy`. Set
`@invalid={{true}}` when the field has an error. Use `@placeholder` for a hint that
disappears as soon as the user enters text.

## Languages

Pass a name as `@language`. The built-in names are `css`, `html`, `javascript`, `json`,
`liquid`, `scss`, `sql`, `text` and `yaml`. An unknown name falls back to plain text.
You can switch languages without replacing the document.

Each language decides what `@languageOptions` accepts. The editor compares this object by
identity. Keep the same object between renders and replace it when the settings change.
An inline `hash` can cause the editor to reconfigure the language on every edit.

When switching languages, update `@language` and `@languageOptions` in the same render.
The editor loads the new language once with the new options. Pass `@languageOptions={{null}}`
to clear the previous language's options.

### Loading failures

The editor and the language load separately. If the editor fails to load, the field shows
an error. If only the language fails, the document stays editable as plain text. Check the
browser console for an unknown name or a failed import. If you switch languages while a
load is pending, only the latest request takes effect.

### SQL

The SQL editor uses the PostgreSQL dialect. To suggest tables and columns, define a schema
once and pass it to the editor. The parent owns the query and supplies the label id.

```gjs
import CodeEditor from "discourse/components/code-editor";

const sqlOptions = {
  schema: {
    posts: ["id", "topic_id", "user_id"],
    topics: ["id", "title"],
  },
};

<template>
  <CodeEditor
    @labelledBy={{@labelId}}
    @language="sql"
    @languageOptions={{sqlOptions}}
    @onChange={{@updateQuery}}
    @value={{@query}}
  />
</template>
```

The [query editor](https://github.com/discourse/discourse/blob/main/plugins/discourse-data-explorer/admin/assets/javascripts/admin/templates/admin-plugins/show/explorer/edit.gjs)
passes the schema through `@languageOptions` and binds `@onSave` to save the query and
`@onSubmit` to run it.

### Liquid

Liquid assumes HTML around the tags. For a plain text template, set `base` to `"text"`.
Give `scope` a sample of the data the template can use. For example, these options let the
editor suggest `username` after `{{ user.` and `title` after `{{ topic.` inside a
`{% for topic in topics %}` loop.

```gjs
import CodeEditor from "discourse/components/code-editor";

const liquidOptions = {
  base: "text",
  scope: {
    user: { username: "sam" },
    topics: [{ title: "Welcome" }],
  },
};

<template>
  <CodeEditor
    @labelledBy={{@labelId}}
    @language="liquid"
    @languageOptions={{liquidOptions}}
    @onChange={{@onChange}}
    @value={{@value}}
  />
</template>
```

If the available variables change while editing, `scope` can be a function returning the
current sample. The editor calls it on each completion. Use `tags` and `filters` to match
the renderer's vocabulary. See `LiquidOptions` in `frontend/discourse/app/lib/liquid-language.ts`
for how to describe or hide individual suggestions.

### Liquid in practice

Start with the template's output format. Then check which variables, tags and filters the
renderer accepts. These options guide completion. The renderer still decides what a
template can do.

- **Plain text.** The [form template output editor](https://github.com/discourse/discourse/blob/main/frontend/discourse/admin/components/form-template/form.gjs)
  uses `base: "text"` for templates such as `{{ answers.name }}`. Its `outputLanguageOptions`
  exposes `answers` and limits filter suggestions to `default` and `join`.
- **HTML.** The [HTML layout editor](https://github.com/discourse/discourse/blob/main/plugins/blog/admin/assets/javascripts/discourse/components/blog-theme-editor.gjs)
  keeps the default HTML base. Its cached `liquidOptions` getter builds suggestions from
  the renderer's catalog. Typing in the template leaves the options object intact.
- **Variables that change while editing.** The [Liquid control](https://github.com/discourse/discourse/blob/main/plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/liquid-control.gjs)
  uses a `scope` function to read the current inputs and the mode selected in another field.
  It adds drag and drop through `@extensions`. As a custom FormKit control, it passes
  `@field.id` as `@inputId` and the visible label's `@field.labelId` as `@labelledBy`.
  This gives the editor an accessible name and lets users click the label to focus it.

### Extra completions

Pass an array of strings as `@completions` to suggest words alongside the language's own
suggestions. This also works without a language. Use it for a fixed vocabulary, such as
the names of variables available in a script.

## Line warnings

JSON marks syntax errors and duplicate keys automatically. To show warnings from your own
checks, pass an array of `{ line, message }` objects as `@lineWarnings`. For example, mark
the second line with a translated message from the caller.

```js
this.warnings = [{ line: 2, message: this.args.warningMessage }];
```

Lines start at **1**. The editor ignores lines outside the document. Hover over a mark to
read its message.

Between checks, the mark follows the original text. If the user inserts a line above
line 2, the mark moves to line 3.

Pass a **new array** after each check. The editor reads the line numbers against the
current document, even when the line numbers and messages match the previous results.
For example, if a user pastes a new stylesheet that replaces `$primary` with `$success`
on the same line, the theme editor's next check marks the line containing `$success`.

When a check finds no warnings, pass `[]`. This clears your underlines and gutter
markers immediately, even if the user deleted all the text on a marked line.

## Keyboard and focus

Tab indents and Shift-Tab outdents. To leave the editor, press Escape and then Tab or
Shift-Tab. Escape first dismisses completions, closes search or simplifies a selection.
Press it again as needed until focus moves to the editor's outer box.

- `@onSave` handles Command-S on macOS and Ctrl-S elsewhere.
- `@onSubmit` handles Command-Enter on macOS and Ctrl-Enter elsewhere.

Both callbacks take no arguments. Read the draft you stored in `@onChange`. Only shortcuts
with a handler are bound when the editor is created.

Use `@autofocus={{true}}` to focus the editor when it loads. `@onFocusIn` and `@onFocusOut`
report changes in focus. With `@disabled={{true}}` the document stays focusable so users
can select and copy text.

## Size and wrapping

Set the height or minimum height on the `.code-editor` wrapper through a class on the
component. Pass `@resizable={{true}}` to let users drag the bottom edge.

Line numbers are on by default. Use `@lineNumbers={{false}}` to hide them and
`@lineWrapping={{true}}` to wrap long lines. The editor reads both settings at creation.
Render a new editor to change them.

## Extending the editor

Use `@extensions` for behaviour specific to one editor. Register a language when several
callers should be able to select the same behaviour by name, including FormKit fields.

Both approaches receive the editor's own modules. Use those in plugins and themes instead
of importing npm packages directly. `CodeEditorParams` lists the available modules.

### Adding an extension

Pass a function as `@extensions`. It runs once when the editor is created and returns an
extension or an array of extensions. For example, pass `@extensions={{this.showWhitespace}}`
to make spaces and tabs visible alongside the selected language's highlighting.

```js
showWhitespace({ cmView }) {
  return cmView.highlightWhitespace();
}
```

For behaviour that needs access to the editor view, use a view plugin. The
[HTML layout editor](https://github.com/discourse/discourse/blob/main/plugins/blog/admin/assets/javascripts/discourse/components/blog-theme-editor.gjs)
uses `cmView.ViewPlugin.define` in `templateExtensions` to keep a reference to the view
while the editor is mounted. Its `destroy` hook clears the reference. Apply edits through
`view.dispatch` so the editor updates undo history and reports the change to `@onChange`.
Leave DOM updates to the editor.

If you use a transaction filter to restrict edits, let configuration changes through.
Rejecting a warning update leaves the previous warnings in place. Once the filter allows
updates again, pass a new `@lineWarnings` array to apply the latest results.

### Registering a language

In a plugin initializer, register a name and a function that loads the language module.
Choose a distinct name. A later registration can override an existing name, including a
built-in one, and triggers a warning.

```js
import { apiInitializer } from "discourse/lib/api";

export default apiInitializer((api) => {
  api.registerCodeEditorLanguage(
    "my-plugin-rules",
    () => import("discourse/plugins/my-plugin/discourse/lib/rules-language")
  );
});
```

For a plugin named `my-plugin`, put the following module in
`plugins/my-plugin/assets/javascripts/discourse/lib/rules-language.js`.
The module's default export receives the editor modules and the caller's
`@languageOptions`. If the caller omits the argument or passes `null`, the builder
receives `undefined`. This example offers the configured rule names as keywords.

```js
export default function rulesLanguage({ cmAutocomplete, cmState }, options) {
  const keywords = options?.keywords ?? ["allow", "deny"];
  const source = cmAutocomplete.completeFromList(
    keywords.map((label) => ({ label, type: "keyword" }))
  );

  return cmState.EditorState.languageData.of(() => [{ autocomplete: source }]);
}
```

Use `@language="my-plugin-rules"` on `CodeEditor` or `@lang="my-plugin-rules"` on a FormKit
code control. The editor adds its highlighting styles and completion UI when it loads a
named language.

## Moving from Ace

Discourse deprecated `AceEditor` in 2026.11.0 (`discourse.ace-editor`). If you use FormKit's
`@type="code"`, the field already uses CodeMirror. Keep passing `@lang` and `@height`.
If you relied on Ace's default CSS highlighting, set `@lang="css"` explicitly.

For a direct invocation, replace the import and update the arguments. For example, this
Ace editor relies on the default mode. Both examples take the stylesheet and callbacks
from the parent component.

```gjs
import AceEditor from "discourse/components/ace-editor";

<template>
  <AceEditor
    style="width: 300px; height: 200px"
    @content={{@styles}}
    @onChange={{@updateStyles}}
    @save={{@saveStyles}}
  />
</template>
```

The equivalent code editor names the language and uses the id of an existing label.

```gjs
import CodeEditor from "discourse/components/code-editor";

<template>
  <CodeEditor
    style="width: 300px; height: 200px"
    @labelledBy={{@labelId}}
    @language="css"
    @onChange={{@updateStyles}}
    @onSave={{@saveStyles}}
    @value={{@styles}}
  />
</template>
```

| AceEditor          | CodeEditor             | What to check                                                                                                               |
| ------------------ | ---------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| `@content`         | `@value`               | Keep your `@onChange` handler. Both editors send the full string.                                                           |
| `@mode`            | `@language`            | The default changed from CSS to plain text. Check the [supported names](#languages).                                        |
| `@save`, `@submit` | `@onSave`, `@onSubmit` | The shortcuts and callback signatures are unchanged.                                                                        |
| `@editorId`        | `@inputId`             | This identifies the editable area. Changing it won't refocus the editor.                                                    |
| `@htmlPlaceholder` | `@placeholder`         | Remove the flag. Strings display as text. For trusted markup only, pass the result of `trustHTML()` from `@ember/template`. |
| `@setWarning`      | `@lineWarnings`        | The caller now supplies warnings. See [Line warnings](#line-warnings).                                                      |

Keep `@disabled`, `@autofocus` and `@resizable`. CodeEditor follows the site's color scheme
and has no `@theme` argument. Move sizing rules from `.ace-wrapper` or `.ace_editor` to a
class on `CodeEditor`. Remove calls that trigger `ace:resize` for this editor.

### Porting SCSS warnings

Ace checked for deprecated color variables and called `@setWarning` with a summary or
`false`. Selecting `@language="scss"` gives you syntax highlighting. Your component now
runs the check and decides whether to show a summary. If you already have Ace annotations,
convert their zero-based rows to one-based lines.

```js
this.warnings = annotations.map(({ row, text }) => ({
  line: row + 1,
  message: text,
}));
```

Pass `@lineWarnings={{this.warnings}}`. For a working example that also shows a summary,
see `colorVariableWarnings` in `frontend/discourse/admin/components/admin-theme-editor.gjs`.

### Updating tests

Replace reads of `element.aceEditor.getSession().getValue()` with `codeEditorValue(target)`.
Use [the editor test helpers](#testing) to make edits. If a page has several editors, give
each invocation a class and pass that selector to the helpers.

## Testing

### Component tests

Use `fillInCodeEditor` to simulate an edit. To check that `@onChange` reached the caller,
assert what the caller stored in its draft.

```gjs
import { tracked } from "@glimmer/tracking";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import CodeEditor from "discourse/components/code-editor";
import { fillInCodeEditor } from "discourse/tests/helpers/code-editor-helper";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | CodeEditor", function (hooks) {
  setupRenderingTest(hooks);

  test("editing JSON updates the caller's draft", async function (assert) {
    const draft = tracked("{}");
    const updateDraft = (value) => {
      draft.value = value;
    };

    await render(
      <template>
        <CodeEditor
          @ariaLabel="Settings"
          @language="json"
          @onChange={{updateDraft}}
          @value={{draft.value}}
        />
      </template>
    );

    await fillInCodeEditor(".code-editor", '{"enabled":true}');
    assert.strictEqual(
      draft.value,
      '{"enabled":true}',
      "the draft contains the edit"
    );
  });
});
```

When testing a save, also assert what the caller saved. To read the whole document, use
`codeEditorValue(target)` because the DOM may only contain the visible lines.
Use `codeEditorView(target)` to inspect the selection or cursor.
`await codeEditorCompletions(view, pos)` gives the labels offered by the language's
completion sources before filtering. Omit `pos` to ask at the end of the document.

### System tests

In a Capybara system spec, use `PageObjects::Components::CodeEditor` to edit the document.
This example opens a local theme's CSS editor and checks that the warning disappears
when the admin replaces a deprecated SCSS variable with a CSS custom property.

```ruby
# frozen_string_literal: true

describe "Theme editor warnings" do
  fab!(:admin)
  fab!(:theme)

  let(:theme_page) { PageObjects::Pages::AdminCustomizeThemes.new }
  let(:editor) { PageObjects::Components::CodeEditor.new }

  it "clears the warning when the admin switches to a CSS custom property" do
    sign_in(admin)
    theme_page.visit_editor(theme)

    editor.set_input("a { color: $primary; }")
    expect(page).to have_css(".field-warning")

    editor.set_input("a { color: var(--primary); }")
    expect(page).to have_no_css(".field-warning")
  end
end
```

`set_input` replaces the whole document. Use `type_input` to append text and
`expect(editor).to have_value(expected)` to check the full document. If the page has
several editors, pass a selector or a Capybara element to the page object's constructor.
