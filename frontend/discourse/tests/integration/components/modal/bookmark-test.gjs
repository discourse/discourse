import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import BookmarkModal from "discourse/components/modal/bookmark";
import ModalContainer from "discourse/components/modal-container";
import { BookmarkFormData } from "discourse/lib/bookmark-form-data";
import { AUTO_DELETE_PREFERENCES } from "discourse/models/bookmark";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | Modal | bookmark", function (hooks) {
  setupRenderingTest(hooks);

  test("picks what happens after the reminder, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const select = ".bookmark-options-panel .d-select";
    let saved;
    pretender.post("/bookmarks.json", (request) => {
      saved = parsePostData(request.requestBody);
      return response({ id: 1 });
    });

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(BookmarkModal, {
      model: {
        bookmark: new BookmarkFormData({
          bookmarkable_id: 1,
          bookmarkable_type: "Post",
          auto_delete_preference: AUTO_DELETE_PREFERENCES.NEVER,
        }),
      },
    });
    await settled();

    assert.dSelect(select).hasValue(AUTO_DELETE_PREFERENCES.NEVER);
    assert
      .dSelect(select)
      .hasLabel(i18n("bookmarks.auto_delete_preference.never"));
    assert
      .dom(`${select}[role='combobox']`)
      .hasAria("labelledby", /\bbookmark-auto-delete-preference-label\b/);

    await dSelect(select).select(AUTO_DELETE_PREFERENCES.ON_OWNER_REPLY);
    await click("#save-bookmark");

    assert.strictEqual(
      saved.auto_delete_preference,
      String(AUTO_DELETE_PREFERENCES.ON_OWNER_REPLY)
    );
  });
});
