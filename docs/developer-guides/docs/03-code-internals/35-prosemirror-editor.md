---
title: Use and extend the rich text editor with ProsemirrorEditor
short_title: ProsemirrorEditor
id: prosemirror-editor
---

<div data-theme-toc="true"> </div>

`ProsemirrorEditor` is the rich text input in Discourse. It takes Markdown, lets the author
edit a formatted document and reports edits as Markdown. `DEditor` wraps it with a toolbar,
a preview and a switch to the Markdown textarea. A host with its own controls can load
`ProsemirrorEditor` directly.

The argument reference is split between `EditorArgs` in
`frontend/discourse/app/lib/composer/text-manipulation.ts` and `ProsemirrorEditorSignature`
in `frontend/discourse/app/static/prosemirror/components/prosemirror-editor.gts`.
Paths below are relative to `frontend/discourse/app/` unless they start with `plugins/`
or `frontend/`.

## Getting started

For a Markdown field with the usual editor controls, render `DEditor`. Keep the Markdown
in the caller and update it from `event.target.value`.

```gjs
import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DEditor from "discourse/ui-kit/d-editor";

export default class DraftEditor extends Component {
  @tracked draft = "";

  @action
  updateDraft(event) {
    this.draft = event.target.value;
  }

  <template>
    <DEditor
      @change={{this.updateDraft}}
      @placeholder={{@placeholder}}
      @value={{this.draft}}
    />
  </template>
}
```

Pass a translated placeholder from the caller. Try typing a few words, making one bold and
switching modes. The same `draft` holds the Markdown in both modes. `DEditor` chooses the initial
mode from the user's preference. Supplying `@forceEditorMode` overrides that choice and
prevents switching.

### Loading the rich text input directly

If you already have your own toolbar and submit behavior, load the component with
`loadRichEditor` from `discourse/lib/load-rich-editor`. It returns a promise for the component
class. This keeps the ProseMirror code out of the initial bundle.

This component loads the editor when the author clicks the button. The caller supplies
a translated `@placeholder` and an `@onSubmit` action.

```gjs
import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import loadRichEditor from "discourse/lib/load-rich-editor";
import DButton from "discourse/ui-kit/d-button";

export default class RichDraftEditor extends Component {
  @tracked draft = "";
  @tracked editorComponent;

  @action
  async enableRichText() {
    this.editorComponent = await loadRichEditor();
  }

  @action
  updateDraft(event) {
    this.draft = event.target.value;
  }

  @action
  submit() {
    this.args.onSubmit(this.draft);
  }

  <template>
    {{#if this.editorComponent}}
      <this.editorComponent
        @change={{this.updateDraft}}
        @onSubmit={{this.submit}}
        @placeholder={{@placeholder}}
        @value={{this.draft}}
      />
    {{else}}
      <DButton
        @action={{this.enableRichText}}
        @label="composer.switch_to_rich_text_no_shortcut"
      />
    {{/if}}
  </template>
}
```

The arguments in the rest of this section belong to `ProsemirrorEditor`. When using
`DEditor`, check `ui-kit/d-editor.gjs` for the arguments it forwards and the ones it supplies
itself. For example, it builds `@keymap` from its toolbar and supplies `@toggleRichEditor`.

## Values and changes

ProseMirror holds a tree of **nodes** (paragraphs, images, text) and **marks** (formatting
applied to inline content, such as bold). Each edit is a **transaction** applied to the
current editor state. The view draws the resulting document and selection.

1. On setup, the editor parses `@value` as Markdown. An omitted value starts empty.
2. After a document edit, the editor serializes the new document and calls
   `@change({ target: { value } })`. The argument has the shape of an input event. Its
   `target` only carries the Markdown value.
3. Pass that string back as `@value`. The editor remembers the last string it produced and
   skips reparsing it. This keeps the selection in place as the author types.
4. A different `@value`, for example a restored draft, replaces the document without calling
   `@change` or adding the replacement to undo history.

Avoid trimming or reformatting the value on each keystroke. Even a whitespace change can
make the editor treat the result as a replacement document.

### Which transactions report changes?

Moving the cursor can change the active toolbar buttons without changing the Markdown.
Selection-only transactions, transactions marked `addToHistory: false` and transactions
whose first step renders a onebox skip `@change`. If an extension edits the document while
the view is updating, the newer edit takes precedence over the pending one.

This matters when writing an extension. Setting `addToHistory: false` on a dispatched edit
also suppresses the host's draft update. Use it for changes such as refreshing a decoration.
See `shouldPublishMarkdown` in `static/prosemirror/lib/onebox-render-step.ts`.

### Changing arguments

| Argument       | What happens                                                                                    |
| -------------- | ----------------------------------------------------------------------------------------------- |
| `@value`       | The editor parses a replacement value as described above.                                       |
| `@disabled`    | The view rechecks whether it is editable. The document stays mounted.                           |
| `@placeholder` | The editor sends a `discourseContextChanged` transaction so the placeholder decoration updates. |

The editor builds its schema, parser, serializer, key bindings and plugins at setup. Render a
new editor to change the extension list, schema, shortcuts or supported Markdown syntax.
An extension can read current context by calling `getContext()` when it needs the value.

## Focus, naming and setup

`@id` and `@class` apply to the editable `.ProseMirror` element inside
`.ProseMirror-container`. The editable element has `role="textbox"` and
`aria-multiline="true"`. The placeholder extension draws a hint in an empty paragraph.
Give the input a descriptive `@placeholder`. The editor also uses it as the accessible name.

`@focusIn` runs on focus. `@focusOut` runs on the next run loop after blur. Both callbacks
take no arguments.

### Working with the selection

`@onSetup` receives a `TextManipulation` instance. Keep it for as long as that input is
mounted. Return a function to remove listeners and release the reference when the editor
switches mode or is destroyed.

```js
@action
setupEditor(editor) {
  this.editor = editor;

  return () => {
    this.editor = null;
  };
}
```

Pass `@onSetup={{this.setupEditor}}` to the input. Setup runs before the initial Markdown
is loaded, so read the selection when the user invokes an action. The cleanup function runs
before the view is destroyed.

| Operation                      | Result in rich text mode                                                                                                                      |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------- |
| `editor.value`                 | Serializes the current document to Markdown.                                                                                                  |
| `editor.getSelected()`         | Returns selected Markdown in `value`, readable text in `plainText`, surrounding text in `pre` and `post`, and positions in `start` and `end`. |
| `editor.insertTypedText(text)` | Inserts literal text at the selection.                                                                                                        |
| `editor.insertText(markdown)`  | Parses Markdown and inserts the first block at the selection.                                                                                 |
| `editor.insertBlock(markdown)` | Parses and inserts the whole fragment, including multiple blocks.                                                                             |
| `editor.focus()`               | Returns keyboard focus to the editor.                                                                                                         |
| `editor.putCursorAtEnd()`      | Moves the selection to the end of the document.                                                                                               |

For example, use `insertTypedText("**word**")` to show the asterisks and
`insertText("**word**")` to insert bold text. Selection positions refer to the document tree.
Slicing the Markdown string at those positions can cut through delimiters. Use
`getSelected().value` for the selected Markdown.

## Enter and keyboard shortcuts

Pass `@onSubmit` to install the submit bindings. The callback takes no arguments, so read
the current Markdown from the caller. With the bindings installed, the first matching row
wins.

| Key and context                                                  | Result                                                     |
| ---------------------------------------------------------------- | ---------------------------------------------------------- |
| Enter, Tab, Up or Down while autocomplete is open                | The editor suppresses its own key bindings for these keys. |
| Control+Enter or Command+Enter                                   | Calls `@onSubmit`.                                         |
| Enter in a top-level paragraph with `@submitOnEnter={{true}}`    | Calls `@onSubmit`.                                         |
| Enter in a top-level paragraph with `@lineBreakOnEnter={{true}}` | Inserts a hard break.                                      |
| Enter elsewhere, including in a list or quote                    | Falls through to the remaining key bindings.               |

Without `@onSubmit`, both Enter options have no effect. This is easy to miss when setting
up a single-paragraph input. The submit bindings run before extension shortcuts.

### Host and extension keymaps

The two keymaps have different conventions. A host can share its `@keymap` with a textarea.
An extension works directly with ProseMirror commands.

|                         | Host `@keymap`                          | Extension `keymap`           |
| ----------------------- | --------------------------------------- | ---------------------------- |
| Shortcut spelling       | `"mod+u"`                               | `"Mod-u"`                    |
| Handler arguments       | Keyboard event                          | Editor state, dispatch, view |
| Consume the key         | Return `false` or omit the return value | Return `true`                |
| Let another handler try | Return `true`                           | Return `false`               |

For a shared shortcut, the extension runs before the host handler.
If multiple extensions bind the same key, the last binding in the extension list wins.
A host handler that consumes the event also stops propagation. See
`static/prosemirror/core/keymap.js` for the built-in chains.

## Choosing extensions for an editor

Loading the component registers the built-in extensions in
`static/prosemirror/extensions/register-default.ts`. By default the editor reads the
registry, including extensions added through the plugin API.

`@extensions` **replaces** that list. To add a behavior to just one editor, read the
registry after loading the component and pass a new array. For example, with
`getExtensions` imported from `discourse/lib/composer/rich-editor-extensions` and
`selectionToolbar` holding your extension, prepare both values before rendering.

```js
const editorComponent = await loadRichEditor();
const extensions = [...getExtensions(), selectionToolbar];
```

Pass the array as `@extensions`. Copying the array keeps the extra behavior local to this
editor. Pushing onto the result of `getExtensions()` would change the shared registry.
The editor filters the list against `@markdownOptions`
and ensures the placeholder extension is present. See [Supporting new syntax](#supporting-new-syntax)
for the filter rules.

`@includeDefault` controls a different layer. It defaults to true and supplies the base
Markdown schema, parsing and serialization rules, input rules and keyboard behavior.
Setting it to false starts with empty node and mark maps. You must supply a working schema,
including the document, paragraph and text types and any types used by the enabled commands.
It doesn't clear the extension registry or remove history and the base keymap.

### Post and chat composers

The post composer uses `DEditor`. A chat composer loads the input directly. Compare
`ui-kit/d-editor.gjs` with
`plugins/chat/assets/javascripts/discourse/components/chat-composer.gjs` when a feature
works in one editor but behaves differently in the other.

| Host requirement             | Arguments                                                                                                                                          |
| ---------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| Resolve references in a post | `@topicId` and `@categoryId` provide the current topic and category.                                                                               |
| Handle mentions              | `@globalMentions` adds names that need no lookup. `@onMentionWarning` receives warning text.                                                       |
| Resolve hashtags             | `@hashtagContext` selects the configuration for looking up hashtag types. Chat passes `"chat-composer"`.                                           |
| Offer image descriptions     | `@composerImageDescriptions` enables the post composer control.                                                                                    |
| Upload attachments           | `@uploadFiles` receives a file array. Return `false` if the host can't handle it.                                                                  |
| Show a contextual toolbar    | `@replaceToolbar` receives the replacement toolbar. Pass `null` to restore the original and an optional owner to avoid dismissing a newer toolbar. |
| Switch modes                 | `@toggleRichEditor` lets the host switch back to the textarea, including after an unsupported token warning.                                       |

On desktop, chat adds a selection toolbar to a copy of the registry. It also sets
`@lineBreakOnEnter={{true}}` and `@trailingParagraph={{false}}`. The latter turns off the
empty paragraph normally added after a final non-paragraph block so the author can type
below it.

## Registering an extension

Use `api.registerRichEditorExtension` to share an extension across editors that use the
registry. This API is experimental and can change without warning. The reference is
`RichEditorExtension` in `lib/composer/rich-editor-extensions.ts`. Built-in examples below
use paths relative to `static/prosemirror/`.

Put this in a [plugin API initializer](13-pluginapi.md) to turn `->` into `→` as you type.

```js
import { apiInitializer } from "discourse/lib/api";

export default apiInitializer((api) => {
  api.registerRichEditorExtension({
    inputRules: {
      match: /->$/,
      handler(state, match, start, end) {
        return state.tr.insertText("→", start, end);
      },
    },
  });
});
```

Open the rich text editor and type `A -> B`. Switch to Markdown and you'll see `A → B`.
The arrow is ordinary text, so the existing parser and serializer already know how to handle it.
Open a draft that already contains `->` and it stays as written. An input rule runs as you type.

The rule matches the text ending at the cursor, including the character being typed. Its handler
returns a **transaction** describing the edit to apply to the current state. Use the supplied
`start` and `end` positions to replace the match. Return `null` to leave the input alone.

By default, rules skip code blocks and inline code. Press Backspace immediately after a rule
fires to undo the substitution. Use `options.inCode`, `options.inCodeMark` and `options.undoable`
on the rule to change those defaults.

Undo restores the visible text. If you try this at the start of an empty paragraph, the
editor shows `->` after Backspace and the Markdown serializer writes `\->`. The backslash
escapes the leading hyphen. Check the displayed text when testing undo and the serialized
value when testing Markdown.

## Choosing an extension point

| What you want to do                                                   | What to supply                          |
| --------------------------------------------------------------------- | --------------------------------------- |
| Transform text as the user types                                      | `inputRules`                            |
| Bind a keyboard shortcut                                              | `keymap`                                |
| Run an edit from the toolbar and show whether it's active             | `commands` and `state`                  |
| Format a range of text                                                | `markSpec`, `parse` and `serializeMark` |
| Add a document element with its own attributes or children            | `nodeSpec`, `parse` and `serializeNode` |
| Give a node interactive controls in the editor                        | `nodeViews`                             |
| Track editor state across transactions or handle events such as paste | `plugins`                               |

Several fields accept a function that Discourse calls with the editor's `PluginParams`.
Use `schema` for the node and mark types available in that editor, `utils` for helpers such as
`convertFromMarkdown` and `convertToMarkdown`, and `getContext()` for the host's settings and
services. For example, the placeholder extension reads `getContext().placeholder` when
the view mounts and handles later changes through `discourseContextChanged` transactions.

Use the supplied modules such as `pmCommands`, `pmState` and `pmView` in plugins and
themes. This keeps your extension on the same ProseMirror instances as the editor.

### ProseMirror plugins

Use `plugins` for behavior that needs to follow transactions or participate in the view's
event handling. For example, this extension marks the editable element when the author has
a selection. The attribute disappears when the selection collapses. It never enters the
document, so copying or saving the text doesn't include it.

```js
const selectionIndicator = {
  plugins({ pmState: { Plugin } }) {
    return new Plugin({
      props: {
        attributes(state) {
          return state.selection.empty ? {} : { "data-has-selection": "true" };
        },
      },
    });
  },
};
```

Register `selectionIndicator` like the input rule above, or include it in one editor's
`@extensions`. The factory runs per editor. Keep mutable state inside that factory or in
the plugin's `state` field so two open editors don't share it.

A factory can return a plugin specification, a `Plugin` instance or an array of either.
Return `[]` to skip the behavior for this editor. If the factory needs to load code
asynchronously, it can return a promise that resolves to a plugin. The editor starts
without waiting for the promise, so use a synchronous factory if the plugin must see
the initial document load.

See `extensions/placeholder.ts` for a decoration that follows context changes and
`extensions/trailing-paragraph.ts` for a plugin that appends a transaction. When appending
transactions, check whether the document already has the desired shape so the plugin
can stop after its own edit.

## Adding a mark

Follow `[u]Hello[/u]` through the built-in underline extension. Here are the parts of
`extensions/underline.ts` that read and write the formatting. Core already registers this
extension, so you can try the example in a composer without installing anything.

```js
const extension = {
  markdownFeatures: ["bbcode-inline"],
  markSpec: {
    underline: {
      before: "link",
      toDOM() {
        return ["u", 0];
      },
      parseDOM: [{ tag: "u" }],
    },
  },
  parse: {
    bbcode_u: { mark: "underline" },
  },
  serializeMark: {
    underline: {
      open: "[u]",
      close: "[/u]",
      mixable: true,
      expelEnclosingWhitespace: true,
    },
  },
};
```

1. Markdown-it recognizes the opening and closing tags. The `bbcode_u` mapping tells the
   editor to apply the `underline` mark to the text between them.
2. `toDOM` draws the mark as `<u>Hello</u>`. The `0` is where ProseMirror puts the content.
3. `serializeMark` writes the delimiters around the marked text. `expelEnclosingWhitespace`
   keeps leading and trailing spaces outside the delimiters. `mixable` lets the serializer
   reorder compatible marks when formatting overlaps.

Pasting HTML takes a different path. The `parseDOM` rule recognizes a `<u>` element in HTML.
If pasted underlines work but reopening a draft loses them, check the Markdown token mapping.

### Supporting new syntax

If the syntax is new to Discourse, first add a [Markdown extension](10-markdown-extensions.md)
so that published posts render it and Markdown-it produces tokens the editor can read.
Use the token name in `parse` and the schema name in the serializer. In the example above,
`bbcode-inline` names the Markdown feature, `bbcode_u` identifies the token pair and
`underline` names the mark.

An editor can support a subset of the Markdown available in posts. Declare the features and
rules your extension needs in `markdownFeatures` and `markdownItRules`. If the host supplies
`featuresOverride`, every required feature must be in that list. The same applies to the host's
`markdownItRules` list. Discourse leaves out the **whole extension** when a requirement is missing,
including its shortcuts. Keep unrelated shortcuts in a separate extension.

### Unsupported tokens

When Markdown-it produces a token the editor can't parse while loading `@value`, the editor
shows a warning. It leaves the current document in place and calls `@toggleRichEditor` on
confirmation or cancellation if the host supplied it. Check the token name, the active
extensions and the host's Markdown options together. A rule that renders correctly in a
published post can still be missing its editor mapping.

## Adding a node

A spoiler can contain several paragraphs or sit inside a sentence. The spoiler extension
uses two nodes so each can hold the right kind of content. Here's the inline part from
`plugins/spoiler-alert/assets/javascripts/lib/rich-editor-extension.js`.

```js
const extension = {
  markdownFeatures: ["spoiler-alert"],
  nodeSpec: {
    inline_spoiler: {
      attrs: { blurred: { default: true } },
      group: "inline",
      inline: true,
      content: "inline*",
      parseDOM: [{ tag: "span.spoiled" }],
      toDOM: () => ["span", { class: "spoiled" }, 0],
    },
  },
  parse: {
    bbcode_spoiler: { block: "inline_spoiler" },
  },
  serializeNode: {
    inline_spoiler(state, node) {
      state.write("[spoiler]");
      state.renderInline(node);
      state.write("[/spoiler]");
    },
  },
};
```

Here `block` tells the Markdown parser to open a node and close it at the matching token.
The schema decides where the node fits. `group: "inline"` lets a paragraph contain it and
`content: "inline*"` lets it contain text with marks. `renderInline` preserves those marks.
Writing `node.textContent` would lose formatting inside the spoiler.

If the inline spoiler ends a paragraph, the built-in `trailing-inline-space` extension adds
a space after it so the author can type outside the spoiler. For example,
`An [spoiler]answer[/spoiler]` serializes with a space after the closing tag. Include it in
the expected Markdown when testing this case.

The block version accepts `block+` children and calls `state.renderContent(node)` between
delimiters on their own lines. Its `wrap_bbcode` parser checks which wrapper it found before
opening or closing a spoiler. When several extensions handle the same token with functions,
return `true` only when yours handled it so the others get a turn. If none handles the
shared token, the parser raises `UnsupportedTokenError`.

### Interactive nodes

Use `nodeViews` when a node needs controls or a preview while editing. For a Glimmer component,
supply a descriptor keyed by the node name. Set `hasContent: true` for editable children.
The descriptor can pass `options` to the component as `@options` and use `shouldRender` to
decide whether to show the view for a particular node.

For example, a node named `callout` with a Glimmer component named `CalloutView` can
declare its view alongside its `nodeSpec`.

```js
const nodeViews = {
  callout: {
    component: CalloutView,
    hasContent: true,
    options: { collapsible: true },
  },
};
```

The wrapper creates a `span` for an inline node or a `div` for a block. Its class is
`composer-callout-node`. Set the descriptor's `name` to change the part between
`composer-` and `-node`.

| Component argument             | Use                                                                                                            |
| ------------------------------ | -------------------------------------------------------------------------------------------------------------- |
| `@node`                        | Read the current node and its attributes.                                                                      |
| `@dom` and `@contentDOM`       | The wrapper and, with `hasContent`, the element where ProseMirror manages editable children.                   |
| `@getPos` and `@view`          | Find the node in the current document and dispatch an edit.                                                    |
| `@pluginParams` and `@options` | Access editor utilities and the options supplied by the descriptor.                                            |
| `@onSetup`                     | Pass the component instance to the wrapper for callbacks such as `selectNode`, `deselectNode` and `stopEvent`. |

Call `getPos()` when the action runs. Earlier edits may have moved the node or removed it.
For a callout whose schema declares a `collapsed` attribute, a toggle action can use a
transaction to change just that attribute.

```js
@action
toggleCollapsed() {
  const { getPos, node, view } = this.args;
  const pos = getPos();

  if (pos !== undefined) {
    view.dispatch(
      view.state.tr.setNodeAttribute(pos, "collapsed", !node.attrs.collapsed)
    );
  }
}
```

Keep anything that must survive reopening the post in the document and write it in the
serializer. For example, the spoiler serializer saves the content and the tags. Revealing a
spoiler in the editor doesn't need to change the Markdown.

## Keyboard shortcuts and toolbar actions

A shortcut maps a key to a ProseMirror command. The underline extension includes this method.

```js
keymap({ pmCommands, schema }) {
  return { "Mod-u": pmCommands.toggleMark(schema.marks.underline) };
}
```

`Mod` means Command on macOS and Control on Windows and Linux. A command receives
`(state, dispatch, view)`. Return `false` when the command doesn't apply so another handler can
try the key. Return `true` when it applies. A caller can omit `dispatch` to ask whether the
command would work, so only dispatch the transaction when that argument is present.

To offer the same edit from the composer toolbar, expose a **command factory** in `commands`.
For example, these methods could go alongside the shortcut in the underline extension.

```js
commands({ pmCommands, schema }) {
  return {
    toggleUnderline: () => pmCommands.toggleMark(schema.marks.underline),
  };
},

state({ schema, utils }, state) {
  return { inUnderline: utils.hasMark(state, schema.marks.underline) };
},
```

`utils.hasMark` checks whether any selected text is underlined. At a cursor, it checks
the marks that would apply to typed text. Discourse merges the fields returned by `state`
into the toolbar state. Calling `toolbarEvent.commands.toggleUnderline()`
focuses the editor and runs the command with the current state, dispatch function and view.

Register the toolbar control separately. See
`plugins/spoiler-alert/assets/javascripts/initializers/spoiler-alert.js` for a menu option
that reads `state.inSpoiler`, calls `toolbarEvent.commands.toggleSpoiler()` in rich text mode
and uses `toolbarEvent.applySurround` in Markdown mode.

## Customizing the composer with the plugin API

Choose the API by where the action should appear. Registering an editor command makes it
available to the view. Each composer decides which controls to show.

| Goal                                                       | API                                              |
| ---------------------------------------------------------- | ------------------------------------------------ |
| Change how rich text is edited                             | `api.registerRichEditorExtension(extension)`     |
| Add a button to the `DEditor` toolbar                      | `api.onToolbarCreate(callback)`                  |
| Add an item to the post composer's options or list menu    | `api.addComposerToolbarPopupMenuOption(options)` |
| Add an inline button or dropdown item to the chat composer | `api.registerChatComposerButton(button)`         |

### Adding a toolbar button

Suppose authors want to insert an arrow without typing the shortcut. The button can use
the toolbar's shared text operations in both Markdown and rich text modes. It works
independently of the input rule above.

```js
import { apiInitializer } from "discourse/lib/api";

export default apiInitializer((api) => {
  api.onToolbarCreate((toolbar) => {
    toolbar.addButton({
      id: "insert-arrow",
      group: "extras",
      icon: "arrow-right",
      title: "my_plugin.insert_arrow",
      perform: (event) => event.addText("→"),
    });
  });
});
```

Define `my_plugin.insert_arrow` in the plugin's client translations. Use a unique button
id and an existing group. The callback runs as each toolbar is built. Read the selection
in `perform` so the action uses the editor and selection current at click time.

For a less frequent action, put it in the options menu instead. Inside the same initializer,
replace the `onToolbarCreate` call with the following registration.

```js
api.addComposerToolbarPopupMenuOption({
  name: "insert-arrow",
  icon: "arrow-right",
  label: "my_plugin.insert_arrow",
  action: (event) => event.addText("→"),
});
```

In the post composer's options menu, use `condition(composer)` to restrict when an item
appears, for example to editing an existing post. Set `menu: "list"` to put an item in
the list dropdown instead. That dropdown doesn't evaluate `condition(composer)`.

### Working with toolbar events

`buildToolbarEvent` in `lib/composer/toolbar.ts` captures the selection and binds the
editor's text operations to it. Both examples above receive this event.

| Member                                                 | When to use it                                                          |
| ------------------------------------------------------ | ----------------------------------------------------------------------- |
| `selected`, `getText()`                                | Read the selection or the whole Markdown document.                      |
| `addText(text)`, `insertBlock(markdown)`               | Insert inline content or one or more blocks at the captured selection.  |
| `applySurround(head, tail, exampleKey)`                | Toggle a recognized mark in rich text or wrap text in delimiters.       |
| `applyList`, `applyHeading`, `formatCode`, `applyLink` | Use the editor's existing formatting behavior.                          |
| `state`, `commands`                                    | Read active formatting and invoke extension commands in rich text mode. |

With an empty selection, `applySurround` toggles a recognized mark for the next text the
author types. The Markdown textarea and the rich text fallback use `exampleKey` to insert
translated example text instead.

For an action that needs a particular command, check for that command before calling it.
A restricted editor may have a commands object without your extension. If the feature is
unavailable there, hide the action. Use the Markdown fallback only where the host can
render the syntax.

## Customizing chat

Chat uses the same rich text component with its own formatting bar, selection toolbar and
composer buttons. A button registered through `onToolbarCreate` won't appear in chat.
The chat button API places controls beside the input or in its dropdown. The formatting
bar builds its own button list in
`plugins/chat/assets/javascripts/discourse/lib/chat-formatting-toolbar.js`.

### Adding a chat action

This dropdown item inserts the same arrow in a channel or thread. Chat provides the API,
so a plugin that also runs without chat can use optional chaining.

```js
import { apiInitializer } from "discourse/lib/api";

export default apiInitializer((api) => {
  api.registerChatComposerButton?.({
    id: "insert-arrow",
    label: "my_plugin.insert_arrow",
    icon: "arrow-right",
    position: "dropdown",
    action() {
      const editor = this.editor;
      editor.addText(editor.getSelected(), "→");
    },
  });
});
```

Chat calls `action` with the composer as `this` and the context as its argument. Use method
syntax to keep that binding. The editor exposes the shared text operations in either mode.
Unlike a toolbar event, `editor.addText` takes the selection as its first argument.

- Set `context` to `"channel"` or `"thread"` to limit the action to one composer.
- Set `position` to `"inline"` for a button beside the input. Supply an icon and use
  `disabled()` to keep the button visible when the action is unavailable.
- Use `displayed()` to control visibility in either position. Dropdown items ignore
  `disabled()`, so hide unavailable actions with `displayed()`. For example, return
  `this.useRichEditor` to show an action only in rich text mode.
- Give each button a unique `id`. Chat ignores a second registration with the same id.

### Enabling custom syntax in chat

An arrow is plain text. For a new Markdown feature, chat must be able to render the saved
message as well as edit it. Suppose a plugin already provides a Markdown feature named
`callout` and a rich editor extension for it.

1. In the extension, declare `markdownFeatures: ["callout"]` and any required
   `markdownItRules`. Register it with `api.registerRichEditorExtension`.
2. In the plugin's `plugin.rb`, enable that same feature for chat. This follows the pattern
   in `plugins/discourse-math/plugin.rb`.
3. Check that the required Markdown-it rules are available in chat. Enabling a feature
   doesn't add rules to `Chat::Message::MARKDOWN_IT_RULES`.

```ruby
after_initialize do
  if respond_to?(:chat) && SiteSetting.chat_enabled
    chat&.enable_markdown_feature("callout")
  end
end
```

The Ruby hook adds the feature name to the server's chat renderer and the feature list sent
to the client. The plugin still needs to supply the Markdown-it rule that implements it.

The chat composer reads `site.markdown_additional_options.chat` and passes
`limited_pretty_text_features` as `featuresOverride` and
`limited_pretty_text_markdown_rules` as `markdownItRules`. Check both lists if the extension
loads in posts but disappears in chat.

### Checking chat behavior

- Rich text in chat requires `enable_composer_picker_and_rich_chat` and the user's rich
  text preference. Switching modes updates the shared composition preference.
- On desktop, selecting text can open a formatting toolbar when the formatting bar and
  contextual toolbar are both absent. Mobile keeps its native selection menu.
- Plain Enter submits in a top-level paragraph on a non-mobile device when the user's send
  shortcut allows it. Otherwise it inserts a line break there. Test both settings if your
  extension handles Enter.
- Try a channel and a thread. Switch modes, send the message and reopen it for editing.
  Check the rendered message as well as the draft. For examples using chat's Markdown
  options, see `plugins/chat/test/javascripts/components/rich-editor-extension-test.gjs`.

## Pasting and dropping content

An input rule only covers typing. For pasted plain text, the built-in
`extensions/markdown-paste.js` supplies a clipboard text parser. It takes the selection
into account, for example when turning lines pasted into an empty list item into a list.

For pasted HTML, check `parseDOM` on each node or mark. Discourse also uses these rules
when converting HTML to Markdown outside a mounted editor. The `discourse/lib/to-markdown`
helper builds a schema from the registered extensions, parses the DOM and serializes the
result. Its serializer factories receive only a subset of the usual parameters. Avoid
depending on a mounted view or `getContext()` in a serializer shared with this path.

Only match a wrapper in `parseDOM` when the HTML supplies enough information to rebuild
the node. A leaf node consumes the wrapper without parsing its children. For example,
the Markdown parser can build a transcript from `[chat]` because it has the original
message source. Copied transcript HTML lacks that source. Leave such wrappers unmatched
so ProseMirror can parse the visible text and formatting inside them.

Test both `view.pasteHTML(html)` and `await toMarkdown(html)` with formatted paragraphs
before and after the copied element. Check that all three parts survive in order. A
serialization error can cause `toMarkdown` to return an empty string for the entire
selection, even when the surrounding paragraphs convert successfully on their own.

Moving a node within the editor can expose a file in the browser's drop event. The editor
stops that event reaching an ancestor upload target to avoid uploading the same content
again. For an external file drop, the editor leaves the file to the host's drop target.
For a host that accepts pasted images as attachments, see `@uploadFiles` and the image
extension's `uploadToHost`.

## Testing

Check both what the author sees and what Discourse saves. For the test setup, see
[Write component tests for Discourse](33-component-tests.md). The `testMarkdown` helper in
`discourse/tests/helpers/rich-editor-helper` takes the input Markdown, the expected editor
HTML and the expected output Markdown after the assertion object.

| Input Markdown       | Editor HTML                 | Output Markdown      |
| -------------------- | --------------------------- | -------------------- |
| `[u]Hello[/u]`       | `<p><u>Hello</u></p>`       | `[u]Hello[/u]`       |
| `Hello [u]World[/u]` | `<p>Hello <u>World</u></p>` | `Hello [u]World[/u]` |

For a plugin test, await `resetRichEditorExtensions()` and register your extension with
`registerRichEditorExtension(extension)` before rendering. Both helpers come from
`discourse/lib/composer/rich-editor-extensions`.

Test typing and pasting separately. Loading Markdown won't trigger an input rule. For the
arrow example, type the two characters, undo the substitution with Backspace and try typing
inside code. For a mark, include a case with nested formatting and one with adjacent spaces.

Use `setupRichEditor(assert, markdown, options)` when the test needs to interact with the
view. It renders `DEditor`, switches modes and returns the test object and normalized
HTML. The helper forces serialization with an edit that inserts and deletes a paragraph.
It strips editor artifacts, including a trailing empty paragraph, from the HTML it returns.

| What to check                            | How to check it                                                                                                 |
| ---------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| Mounting leaves a draft untouched        | Render directly and record `@change` calls. See `open-document-test.gjs` in the component test directory below. |
| Repeated mode switches                   | Pass `multiToggle: true` to `setupRichEditor`.                                                                  |
| A restricted host                        | Pass `markdownOptions` with the host's allowed features and rules.                                              |
| An extension that opens a menu or dialog | Pass `withMenus: true` to mount the menu and modal containers.                                                  |
| A trailing paragraph or cursor position  | Inspect the live view through the returned test object's `view` property.                                       |
| HTML converted outside the editor        | Test `toMarkdown(html)` separately. See `plugins/spoiler-alert/test/javascripts/unit/lib/to-markdown-test.js`.  |

Run the built-in underline and chat cases separately. Each invocation targets one suite.
Use `--standalone` if you don't have a running Rails server and built assets.

```bash
bin/qunit frontend/discourse/tests/integration/components/prosemirror-editor/underline-test.js
bin/qunit plugins/chat/test/javascripts/components/rich-editor-extension-test.gjs
```
