import { render, triggerEvent, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import FormUpload from "discourse/components/form-template-field/upload";
import noop from "discourse/helpers/noop";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { createFile } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | FormTemplateField | Upload",
  function (hooks) {
    setupRenderingTest(hooks);

    for (const [name, type] of [
      ["diagnostics.txt", "text/plain"],
      ["video.mp4", "video/mp4"],
    ]) {
      test(`rejects ${name} before uploading when the field only allows images`, async function (assert) {
        this.siteSettings.authorized_extensions = "png|txt|mp4";
        const attributes = { file_types: ".png" };
        const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");

        pretender.post("/uploads.json", () => {
          assert.step("upload");
          return response({
            file_name: "image.png",
            url: "/uploads/image.png",
            short_url: "upload://image.png",
            width: 1,
            height: 1,
          });
        });

        await render(
          <template>
            <FormUpload
              @attributes={{attributes}}
              @id="test-upload"
              @onChange={{noop}}
            />
          </template>
        );

        await triggerEvent("#test-upload-uploader", "change", {
          files: [createFile(name, type)],
        });

        assert.true(
          alert.calledOnceWithExactly(
            i18n("pick_files_button.unsupported_file_picked", { types: ".png" })
          ),
          "the field explains which file types are allowed"
        );

        await triggerEvent("#test-upload-uploader", "change", {
          files: [createFile("image.png")],
        });
        await waitFor(".form-template-field__uploaded-files a");

        assert.verifySteps(["upload"], "only the allowed file is uploaded");
        assert
          .dom(".form-template-field__uploaded-files a")
          .hasText("image.png", "the allowed file is attached");
        assert.true(
          alert.calledOnce,
          "the allowed file does not show an error"
        );
      });
    }

    test("sets required attribute when validation is required", async function (assert) {
      const attributes = {};
      const validations = { required: true };

      await render(
        <template>
          <FormUpload
            @attributes={{attributes}}
            @id="test-upload"
            @onChange={{noop}}
            @validations={{validations}}
          />
        </template>
      );

      assert.dom("input[name='test-upload']").hasAttribute("required");
    });

    test("does not set required attribute when validation is not required", async function (assert) {
      const attributes = {};
      const validations = {};

      await render(
        <template>
          <FormUpload
            @attributes={{attributes}}
            @id="test-upload"
            @onChange={{noop}}
            @validations={{validations}}
          />
        </template>
      );

      assert.dom("input[name='test-upload']").doesNotHaveAttribute("required");
    });
  }
);
