/* eslint-disable qunit/no-conditional-assertions */
import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import EmojiUploader from "discourse/admin/components/emoji-uploader";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { createFile } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

let requestNumber;

module("Integration | Component | EmojiUploader", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    requestNumber = 0;
    this.emojiGroups = ["default", "cool-emojis"];

    pretender.post("/admin/config/emoji.json", () => {
      requestNumber++;

      if (requestNumber === 1) {
        return response({
          group: "cool-emojis",
          name: "okay",
          created_by: "benji",
          url: "//upload.s3.dualstack.us-east-2.amazonaws.com/original/1X/123.png",
        });
      } else if (requestNumber === 2) {
        return response({
          group: "cool-emojis",
          name: null,
          url: "//upload.s3.dualstack.us-east-2.amazonaws.com/original/1X/456.png",
        });
      }
    });
  });

  test("uses the selected group for the upload", async function (assert) {
    const done = assert.async();
    const onDone = (upload, group) => {
      assert.strictEqual(group, "cool-emojis");
      done();
    };

    await render(
      <template>
        <EmojiUploader @done={{onDone}} @emojiGroups={{this.emojiGroups}} />
      </template>
    );

    await selectKit("#emoji-group-selector").expand();
    await selectKit("#emoji-group-selector").selectRowByValue("cool-emojis");

    const image = createFile("avatar.png");

    await this.container
      .lookup("service:app-events")
      .trigger("upload-mixin:emoji-uploader:add-files", image);
  });

  test("does not clear the selected group between multiple uploads", async function (assert) {
    const done = assert.async();
    let uploadDoneCount = 0;
    const onDone = (upload, group) => {
      uploadDoneCount++;
      assert.strictEqual(group, "cool-emojis");

      if (uploadDoneCount === 2) {
        done();
      }
    };

    await render(
      <template>
        <EmojiUploader @done={{onDone}} @emojiGroups={{this.emojiGroups}} />
      </template>
    );

    await selectKit("#emoji-group-selector").expand();
    await selectKit("#emoji-group-selector").selectRowByValue("cool-emojis");

    const image = createFile("avatar.png");
    const image2 = createFile("avatar2.png");

    await this.container
      .lookup("service:app-events")
      .trigger("upload-mixin:emoji-uploader:add-files", [image, image2]);
  });

  test("clears the name after the first upload to avoid duplicate names", async function (assert) {
    const done = assert.async();
    let uploadDoneCount = 0;
    const onDone = (upload) => {
      uploadDoneCount++;

      if (uploadDoneCount === 1) {
        assert.strictEqual(upload.name, "okay");
      }

      if (uploadDoneCount === 2) {
        assert.strictEqual(upload.name, null);
        done();
      }
    };

    await render(
      <template>
        <EmojiUploader @done={{onDone}} @emojiGroups={{this.emojiGroups}} />
      </template>
    );

    await selectKit("#emoji-group-selector").expand();
    await selectKit("#emoji-group-selector").selectRowByValue("cool-emojis");
    await fillIn("#emoji-name", "okay");

    const image = createFile("avatar.png");
    const image2 = createFile("avatar2.png");
    await this.container
      .lookup("service:app-events")
      .trigger("upload-mixin:emoji-uploader:add-files", [image, image2]);
  });

  test("sets the created_by field with username", async function (assert) {
    const done = assert.async();
    const onDone = (upload) => {
      assert.strictEqual(upload.created_by, "benji");
      done();
    };

    await render(
      <template>
        <EmojiUploader
          @createdBy={{this.createdBy}}
          @done={{onDone}}
          @emojiGroups={{this.emojiGroups}}
        />
      </template>
    );

    const image = createFile("avatar.png");
    await this.container
      .lookup("service:app-events")
      .trigger("upload-mixin:emoji-uploader:add-files", [image]);
  });

  module("with the new select controls", function (selectHooks) {
    const select = ".form-kit__field-input-combo-box .d-select";

    selectHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("uploads to the picked group", async function (assert) {
      const done = assert.async();
      const onDone = (upload, group) => {
        assert.strictEqual(group, "cool-emojis");
        done();
      };

      await render(
        <template>
          <EmojiUploader @done={{onDone}} @emojiGroups={{this.emojiGroups}} />
        </template>
      );

      assert.dSelect(select).hasValue("default");
      assert
        .dom("#emoji-group-selector[role='combobox']")
        .hasAria("labelledby", "emoji-group-selector-label");

      await dSelect(select).select("cool-emojis");
      assert.dSelect(select).hasLabel("cool-emojis");

      await this.container
        .lookup("service:app-events")
        .trigger("upload-mixin:emoji-uploader:add-files", [
          createFile("avatar.png"),
        ]);
    });

    test("uploads to a new group", async function (assert) {
      const done = assert.async();
      const onDone = (upload, group) => {
        assert.strictEqual(group, "night rides");
        done();
      };

      await render(
        <template>
          <EmojiUploader @done={{onDone}} @emojiGroups={{this.emojiGroups}} />
        </template>
      );

      await dSelect(select).search(" night rides ");
      await click("[role='option'].--create");
      assert.dSelect(select).hasLabel("night rides");

      await dSelect(select).open();
      assert
        .dom("[role='option'][data-value='night rides']")
        .exists("the new group joins the list");
      await dSelect(select).close();

      await this.container
        .lookup("service:app-events")
        .trigger("upload-mixin:emoji-uploader:add-files", [
          createFile("avatar.png"),
        ]);
    });
  });
});
