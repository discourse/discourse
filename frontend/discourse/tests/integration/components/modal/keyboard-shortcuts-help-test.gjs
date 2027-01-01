import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import KeyboardShortcutsHelp from "discourse/components/modal/keyboard-shortcuts-help";
import ModalContainer from "discourse/components/modal-container";
import { formatShortcut } from "discourse/lib/shortcut-format";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

const keycaps = (shortcut) =>
  formatShortcut(shortcut)
    .keys.map((key) => key.label)
    .join(" ");

module(
  "Integration | Component | Modal | KeyboardShortcutsHelp",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: everything-on.command-center.keyboard-help
    test("lists both shortcuts that open the admin's search", async function (assert) {
      this.siteSettings.enable_command_center = true;

      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(KeyboardShortcutsHelp);
      await settled();

      assert
        .dom(".shortcut-category-admin tbody tr:first-child")
        .includesText(i18n("keyboard_shortcuts_help.admin.search_open"))
        .includesText(keycaps("mod+k"))
        .includesText(keycaps("mod+/"));
    });

    test("lists no full page search with the new admin navigation, which has none", async function (assert) {
      const fullPage = i18n("keyboard_shortcuts_help.admin.search_full_page");
      this.siteSettings.enable_command_center = true;

      await render(<template><ModalContainer /></template>);
      const modal = this.owner.lookup("service:modal");
      modal.show(KeyboardShortcutsHelp);
      await settled();
      assert.dom(".shortcut-category-admin").includesText(fullPage);
      modal.close();
      await settled();

      this.siteSettings.admin_new_navigation = true;
      modal.show(KeyboardShortcutsHelp);
      await settled();
      assert.dom(".shortcut-category-admin").doesNotIncludeText(fullPage);
    });
  }
);
