import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import uploadingFilenamePattern from "discourse/lib/uploading-filename-pattern";
import I18n from "discourse-i18n";

module("Unit | Lib | uploading-filename-pattern", function (hooks) {
  setupTest(hooks);

  test("captures the filename regardless of translated punctuation", function (assert) {
    const translation = sinon.stub(
      I18n.translations[I18n.locale].js,
      "uploading_filename"
    );
    for (const format of [
      "Uploading: %{filename}…",
      "Wird hochgeladen: %{filename} …",
      "A enviar: %{filename}",
      "Nalagam: %{filename}...",
      "正在上传：%{filename}…",
      "Վերբեռնում՝ %{filename}…",
    ]) {
      translation.value(format);
      const text = format.replace("%{filename}", "my image.png");
      const pattern = new RegExp(`^${uploadingFilenamePattern("(.+?)")}$`);
      assert.strictEqual(text.match(pattern)?.[1], "my image.png", format);
    }
  });
});
