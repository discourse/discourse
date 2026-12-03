import { array } from "@ember/helper";
import Service from "@ember/service";
import { render, settled, triggerKeyEvent } from "@ember/test-helpers";
import { TextSelection } from "prosemirror-state";
import { module, test } from "qunit";
import selectionToolbarExtension from "discourse/lib/composer/selection-toolbar-extension";
import ProsemirrorEditor from "discourse/static/prosemirror/components/prosemirror-editor";
import table from "discourse/static/prosemirror/extensions/table";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | prosemirror-editor - selection toolbar",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(async function () {
      // floating menus don't mount in rendering tests
      this.menu = { expanded: true, content: document.createElement("div") };
      this.menu.content.innerHTML = '<button tabindex="0"></button>';
      this.menu.destroy = () => this.menu.content.remove();
      document.querySelector("#ember-testing").append(this.menu.content);
      const menu = this.menu;
      const triggers = (this.triggers = []);
      this.owner.unregister("service:menu");
      this.owner.register(
        "service:menu",
        class extends Service {
          show = async (trigger) => {
            triggers.push(trigger);
            return menu;
          };
        }
      );

      const toolbar = selectionToolbarExtension(() => ({}));
      const value = "| a | b |\n| - | - |\n| one | two |";
      const handleSetup = (textManipulation) => {
        this.view = textManipulation.view;
      };

      await render(
        <template>
          <ProsemirrorEditor
            @extensions={{array table toolbar}}
            @onSetup={{handleSetup}}
            @value={{value}}
          />
        </template>
      );

      this.select = async (from, to) => {
        this.view.focus();
        this.view.dispatch(
          this.view.state.tr.setSelection(
            TextSelection.create(this.view.state.doc, from, to)
          )
        );
        await settled();
      };
      this.cellStart = (text) => {
        let found;
        this.view.state.doc.descendants((node, pos) => {
          if (node.isText && node.text === text) {
            found = pos;
          }
        });
        return found;
      };
    });

    test("keeps its trigger while the selection changes", async function (assert) {
      const start = this.cellStart("one");
      await this.select(start, start + 2);
      await this.select(start, start + 3);

      assert.false(
        "trigger" in this.menu,
        "a new trigger would re-render the open menu"
      );
    });

    test("opens with a new trigger each time", async function (assert) {
      const start = this.cellStart("one");
      await this.select(start, start + 2);
      await this.select(start, start);
      await this.select(start, start + 2);

      assert.strictEqual(this.triggers.length, 2);
      assert.strictEqual(
        this.triggers[1].contextElement,
        this.view.dom,
        "positioned against the editor, so it follows its scrolling"
      );
      assert.notStrictEqual(
        this.triggers[0],
        this.triggers[1],
        "a menu still closing would be found by its old trigger"
      );
    });

    test("leaves Tab to the table inside a cell", async function (assert) {
      const start = this.cellStart("one");
      await this.select(start, start + 3);
      await triggerKeyEvent(this.view.dom, "keydown", "Tab");

      assert.strictEqual(
        this.view.state.selection.from,
        this.cellStart("two"),
        "moves to the next cell"
      );
    });
  }
);
