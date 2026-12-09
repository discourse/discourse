import { render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import AddAllTopicsModal from "discourse/plugins/documentation/discourse/components/doc-category-index-editor/add-all-topics-modal";

module("Integration | Component | AddAllTopicsModal", function (hooks) {
  setupRenderingTest(hooks);

  test("explains when the editor is replaced while loading missing topics", async function (assert) {
    const editor = {
      args: { categoryId: 1 },
      sections: [],
      allSections: [],
      unindexedDestinations: [],
    };
    const listing = Promise.withResolvers();
    pretender.post("/doc-categories/indexes/1/unindexed_topics", async () => {
      await listing.promise;
      return response({ topics: [{ id: 1 }], total_count: 1, per_page: 50 });
    });
    await render(<template><ModalContainer /></template>);
    this.owner
      .lookup("service:modal")
      .show(AddAllTopicsModal, { model: { editor } });
    try {
      await waitFor(".d-modal__body .spinner");
      editor.isDestroying = true;
    } finally {
      listing.resolve();
      await settled();
    }
    assert
      .dom("#modal-alert")
      .includesText("The sidebar changed.", "explains the stale preview");
    assert
      .dom(".d-modal__footer .btn-primary")
      .doesNotExist("prevents applying the stale changes");
  });
});
