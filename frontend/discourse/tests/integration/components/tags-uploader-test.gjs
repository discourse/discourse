import { getOwner } from "@ember/owner";
import { render, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import TagsUploader from "discourse/admin/components/tags-uploader";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { createFile } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module("Integration | Component | TagsUploader", function (hooks) {
  setupRenderingTest(hooks);

  // parity: tags.pbc.upload
  test("uploads a CSV of tags, then closes, refreshes and confirms", async function (assert) {
    const alert = sinon.stub(getOwner(this).lookup("service:dialog"), "alert");
    let uploaded = false;
    let closed = false;
    let refreshed = false;
    pretender.post("/tags/upload.json", () => {
      uploaded = true;
      return response({});
    });
    const closeModal = () => (closed = true);
    const refresh = () => (refreshed = true);

    await render(
      <template>
        <TagsUploader
          @closeModal={{closeModal}}
          @id="tags-uploader"
          @refresh={{refresh}}
        />
      </template>
    );

    await this.container
      .lookup("service:app-events")
      .trigger(
        "upload-mixin:tags-uploader:add-files",
        createFile("tags.csv", "text/csv")
      );
    await waitUntil(() => alert.called, { timeout: 5000 });

    assert.true(uploaded, "posts the file to /tags/upload");
    assert.true(closed, "closes the modal");
    assert.true(refreshed, "refreshes the tags list");
    assert.true(
      alert.calledWith(i18n("tagging.upload_successful")),
      "confirms the upload"
    );
  });
});
