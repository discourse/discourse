import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import UploadedImageList from "discourse/admin/components/modal/uploaded-image-list";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Modal | UploadedImageList", function (hooks) {
  setupRenderingTest(hooks);

  // parity: settings.pbc.uploaded-image-list-modal
  test("removes an image and hands the remaining list back on Close", async function (assert) {
    let saved;
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(UploadedImageList, {
      model: {
        title: "admin.site_settings.selectable_avatars.title",
        value: "/images/a.png|/images/b.png",
        changeValue: (value) => (saved = value),
      },
    });
    await settled();

    assert
      .dom(".uploaded-image-list .selectable-avatar")
      .exists({ count: 2 }, "shows every image of the setting");

    await click(".uploaded-image-list .selectable-avatar");
    assert
      .dom(".uploaded-image-list .selectable-avatar")
      .exists({ count: 1 }, "clicking an image removes it");

    await click(".uploaded-image-list .btn-primary");
    assert.strictEqual(saved, "/images/b.png", "Close saves what is left");
    assert.dom(".uploaded-image-list").doesNotExist("and closes the modal");
  });
});
