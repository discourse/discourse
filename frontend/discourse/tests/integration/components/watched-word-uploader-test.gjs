import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import WatchedWordUploader from "discourse/admin/components/watched-word-uploader";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { createFile } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module("Integration | Component | WatchedWordUploader", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.post("/admin/customize/watched_words/upload.json", function () {
      return response(200, {});
    });
  });

  test("sets the proper action key on uploads", async function (assert) {
    const dialog = getOwner(this).lookup("service:dialog");
    sinon.stub(dialog, "alert");

    const done = assert.async();
    this.set("actionNameKey", "flag");
    this.set("doneUpload", function () {
      assert.strictEqual(
        Object.entries(
          this.uppyUpload.uppyWrapper.uppyInstance.getState().files
        )[0][1].meta.action_key,
        "flag"
      );
      assert.true(
        dialog.alert.calledWith(
          i18n("admin.watched_words.form.upload_successful")
        ),
        "alert shown"
      );
      done();
    });

    await render(
      <template>
        <WatchedWordUploader
          @actionKey={{this.actionNameKey}}
          @done={{this.doneUpload}}
        />
      </template>
    );

    const words = createFile("watched-words.txt");
    await this.container
      .lookup("service:app-events")
      .trigger("upload-mixin:watched-word-uploader:add-files", words);
  });

  test("does not overwrite an already visible dialog on upload completion", async function (assert) {
    const dialog = getOwner(this).lookup("service:dialog");
    dialog.show = true;
    sinon.stub(dialog, "alert");

    const done = assert.async();
    this.actionNameKey = "replace";
    this.doneUpload = () => {
      assert.false(
        dialog.alert.called,
        "keeps the existing dialog visible instead of overwriting it"
      );
      done();
    };

    await render(
      <template>
        <WatchedWordUploader
          @actionKey={{this.actionNameKey}}
          @done={{this.doneUpload}}
        />
      </template>
    );

    const words = createFile("watched-words.txt");
    await this.container
      .lookup("service:app-events")
      .trigger("upload-mixin:watched-word-uploader:add-files", words);
  });
});
