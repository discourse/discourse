import Service from "@ember/service";
import {
  blur,
  focus,
  render,
  settled,
  triggerEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import InspectorRichTextField from "discourse/plugins/discourse-wireframe/discourse/components/editor/inspector/fields/inspector-rich-text-field";

// Minimal FormKit FieldData stand-in: the control reads `.value` / `.name`
// and writes through `.set`, recording each commit for assertions.
function makeCustom(value, name = "text") {
  return {
    name,
    value,
    commits: [],
    set(next) {
      this.value = next;
      this.commits.push(next);
    },
  };
}

// Stub selection service: the selection identity the read-only guard compares
// against, plus the live-value lookup (`selectedBlockData`) the editor seeds
// from. `selectedBlockData` is null by default, so the editor falls back to the
// FormKit draft (`@custom.value`).
class StubWireframeService extends Service {
  selectedBlockKey = null;

  selectedBlockData = null;
}

// Stub in-place text service: the read-only guard reads the session identity
// (`isActive` / `argName` / `blockKey`) off the in-place text leaf directly.
class StubInlineEditService extends Service {
  isActive = false;

  argName = null;

  blockKey = null;
}

module("Integration | Wireframe | InspectorRichTextField", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    // The field reads the selection identity off the selection service; back
    // it with one stub instance registered under both ids so the tests can
    // mutate it through either lookup.
    const wireframe = new StubWireframeService(this.owner);
    this.owner.unregister("service:wireframe-workspace");
    this.owner.register("service:wireframe-workspace", wireframe, {
      instantiate: false,
    });
    this.owner.unregister("service:wireframe-selection");
    this.owner.register("service:wireframe-selection", wireframe, {
      instantiate: false,
    });
    this.owner.unregister("service:wireframe-inplace-text");
    this.owner.register(
      "service:wireframe-inplace-text",
      StubInlineEditService
    );
  });

  test("heading schema mounts the editor with a formatting toolbar", async function (assert) {
    const custom = makeCustom("Hello");
    await render(
      <template>
        <InspectorRichTextField @custom={{custom}} @schema="heading" />
      </template>
    );

    assert
      .dom(".wireframe-inspector-rich-text__toolbar")
      .exists("the bold / italic / link toolbar renders");
    assert
      .dom(".wireframe-inspector-rich-text__btn")
      .exists({ count: 3 }, "three formatting buttons");
    assert
      .dom(".wireframe-inspector-rich-text__editor .wf-rich-text-editor")
      .exists("the ProseMirror editor mounted into the control");
  });

  test("plain schema mounts the editor without a toolbar", async function (assert) {
    const custom = makeCustom("Label");
    await render(
      <template>
        <InspectorRichTextField @custom={{custom}} @schema="plain" />
      </template>
    );

    assert
      .dom(".wireframe-inspector-rich-text__toolbar")
      .doesNotExist("plain has no marks, so no toolbar");
    assert
      .dom(".wireframe-inspector-rich-text__editor .wf-rich-text-editor")
      .exists("the editor still mounts");
  });

  test("goes inert (dimmed, formatting kept, buttons disabled) while the canvas edits this target", async function (assert) {
    const stub = this.owner.lookup("service:wireframe-workspace");
    stub.selectedBlockKey = "block-1";
    const inlineEdit = this.owner.lookup("service:wireframe-inplace-text");
    inlineEdit.isActive = true;
    inlineEdit.argName = "text";
    inlineEdit.blockKey = "block-1";

    const custom = makeCustom({
      type: "doc",
      content: [{ type: "text", text: "Hi", marks: [{ type: "strong" }] }],
    });

    await render(
      <template>
        <InspectorRichTextField @custom={{custom}} @schema="heading" />
      </template>
    );

    // Same editor element, just dimmed — no component swap (no layout shift).
    assert
      .dom(".wireframe-inspector-rich-text__editor.--disabled")
      .exists("the editor box is marked inert");
    // Formatting is preserved because the live editor keeps rendering the doc.
    assert
      .dom(".wireframe-inspector-rich-text__editor .wf-rich-text-editor strong")
      .hasText(
        "Hi",
        "marks still render (not flattened to plain text/markdown)"
      );
    assert
      .dom(".wireframe-inspector-rich-text__btn:not([disabled])")
      .doesNotExist("every toolbar button is disabled while inert");
  });

  test("seeds from the live block-arg value, not a stale FormKit draft", async function (assert) {
    const stub = this.owner.lookup("service:wireframe-workspace");
    stub.selectedBlockKey = "block-1";
    // `text` is a declared block arg whose live value diverged from the draft
    // (e.g. a canvas edit committed it). The editor must show the live value.
    stub.selectedBlockData = {
      metadata: { args: { text: {} } },
      args: { text: "live value" },
    };

    const custom = makeCustom("stale draft");

    await render(
      <template>
        <InspectorRichTextField @custom={{custom}} @schema="heading" />
      </template>
    );

    assert
      .dom(".wireframe-inspector-rich-text__editor .wf-rich-text-editor")
      .hasText(
        "live value",
        "seeds from the live entry args, not the frozen FormKit draft"
      );
  });

  test("typing updates a block argument while the editor stays focused", async function (assert) {
    const selection = this.owner.lookup("service:wireframe-selection");
    selection.selectedBlockData = {
      metadata: { args: { text: { type: "richInline" } } },
      args: {},
    };
    const custom = makeCustom("");
    await render(
      <template>
        <InspectorRichTextField @custom={{custom}} @schema="heading" />
      </template>
    );

    await focus(".wf-rich-text-editor");
    document.execCommand("insertText", false, "Hello");
    await settled();

    assert.dom(".wf-rich-text-editor").isFocused("typing retains focus");
    assert.deepEqual(
      custom.commits,
      ["Hello"],
      "the canvas receives the edit before blur"
    );

    await blur(".wf-rich-text-editor");
    assert.deepEqual(
      custom.commits,
      ["Hello"],
      "blur does not repeat the update"
    );
  });

  test("container labels still commit once on blur", async function (assert) {
    const custom = makeCustom("", "label");
    await render(
      <template>
        <InspectorRichTextField @custom={{custom}} @schema="plain" />
      </template>
    );

    await focus(".wf-rich-text-editor");
    document.execCommand("insertText", false, "Tab");
    await settled();
    assert.deepEqual(custom.commits, [], "typing avoids a structural update");

    await blur(".wf-rich-text-editor");
    assert.deepEqual(
      custom.commits,
      ["Tab"],
      "leaving the control commits the label"
    );
  });

  test("does not commit when nothing changed", async function (assert) {
    const custom = makeCustom("Hello");
    await render(
      <template>
        <InspectorRichTextField @custom={{custom}} @schema="heading" />
      </template>
    );

    // Focus leaves the control entirely (relatedTarget outside the root).
    await triggerEvent(".wireframe-inspector-rich-text", "focusout", {
      relatedTarget: document.body,
    });

    assert.deepEqual(
      custom.commits,
      [],
      "an unchanged edit session writes nothing back (dirty check)"
    );
  });
});
