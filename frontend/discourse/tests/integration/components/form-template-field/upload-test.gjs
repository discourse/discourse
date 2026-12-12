import { getOwner } from "@ember/owner";
import {
  click,
  find,
  render,
  triggerEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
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

    test("removes saved uploads individually", async function (assert) {
      const value =
        "![first.png|10x10](https://example.com/first.png)\n[second.pdf|attachment](https://example.com/second.pdf) (2 KB)";
      const attributes = { allow_multiple: true };
      const changed = [];
      const onChange = () =>
        changed.push(find("textarea[name='test-upload']").value);
      await render(
        <template>
          <FormUpload
            @attributes={{attributes}}
            @id="test-upload"
            @onChange={{onChange}}
            @value={{value}}
          />
        </template>
      );
      assert
        .dom(".form-template-field__uploaded-files li")
        .exists({ count: 2 }, "saved uploads have separate controls");
      assert.dom(".form-template-field__uploaded-files img").doesNotExist();
      assert
        .dom(".form-template-field__uploaded-files")
        .includesText("first.png");
      assert.dom("textarea[name='test-upload']").hasValue(value);
      await click(".form-template-field__remove-upload");
      assert
        .dom("textarea[name='test-upload']")
        .hasValue(
          value.split("\n")[1],
          "removing one preserves the other upload"
        );
      await click(".form-template-field__remove-upload");
      assert
        .dom("textarea[name='test-upload']")
        .hasValue("", "all uploads can be removed");
      assert.deepEqual(
        changed,
        [value.split("\n")[1], ""],
        "each removal notifies the composer after updating the input"
      );
    });

    test("rejects unsupported files once with the effective field types", async function (assert) {
      this.siteSettings.authorized_extensions = "png|txt|mp3";
      this.siteSettings.authorized_extensions_for_staff = "";
      const attributes = { file_types: ".png, .jpg, .txt" };
      const alert = sinon.stub(
        getOwner(this).lookup("service:dialog"),
        "alert"
      );

      pretender.post("/uploads/lookup-urls", () =>
        response([{ short_url: "upload://abc.txt", url: "/uploads/abc.txt" }])
      );
      const requests = [];
      pretender.post("/uploads.json", (request) => {
        const file = request.requestBody.get("file");
        requests.push(file.name);
        return response({
          file_name: file.name,
          short_url: "upload://abc.txt",
          url: "/uploads/abc.txt",
          human_filesize: "10 B",
        });
      });

      await render(
        <template>
          <FormUpload
            @attributes={{attributes}}
            @id="report"
            @onChange={{noop}}
          />
        </template>
      );

      for (const [name, type] of [
        ["clip.mkv", "video/x-matroska"],
        ["audio.mp3", "audio/mpeg"],
        ["image.jpg", "image/jpeg"],
      ]) {
        alert.resetHistory();
        await triggerEvent("input[type=file]", "change", {
          files: [createFile(name, type)],
        });
        await waitUntil(() => alert.called);
        assert.true(
          alert.calledOnceWithExactly(
            i18n("pick_files_button.unsupported_file_picked", {
              types: ".png, .txt",
            })
          ),
          name
        );
        assert.dom(".form-template-field__uploaded-files").doesNotExist();
      }

      alert.resetHistory();
      await triggerEvent("input[type=file]", "change", {
        files: [createFile("DxDiag.TXT", "text/plain")],
      });
      await waitFor(".form-template-field__uploaded-files li");
      assert.deepEqual(requests, ["DxDiag.TXT"]);
      assert.true(
        alert.notCalled,
        "the accepted DxDiag file produces no alert"
      );
    });

    test("shows why uploads are unavailable when no configured extension is allowed", async function (assert) {
      this.siteSettings.authorized_extensions = "png";
      this.siteSettings.authorized_extensions_for_staff = "";
      const attributes = { file_types: ".jpg" };
      await render(
        <template>
          <FormUpload
            @attributes={{attributes}}
            @id="report"
            @onChange={{noop}}
          />
        </template>
      );
      assert
        .dom("input[type=file]")
        .doesNotExist("there is no usable file picker");
      assert
        .dom(".form-template-field__upload-unavailable")
        .hasText(
          i18n("post.errors.no_uploads_authorized"),
          "the field explains why"
        );
    });

    test("explains both MIME and site extension restrictions", async function (assert) {
      this.siteSettings.authorized_extensions = "png";
      this.siteSettings.authorized_extensions_for_staff = "";
      const attributes = { file_types: "image/*" };
      const alert = sinon.stub(
        getOwner(this).lookup("service:dialog"),
        "alert"
      );
      await render(
        <template>
          <FormUpload
            @attributes={{attributes}}
            @id="report"
            @onChange={{noop}}
          />
        </template>
      );
      await triggerEvent("input[type=file]", "change", {
        files: [createFile("photo.jpg", "image/jpeg")],
      });
      await waitUntil(() => alert.called);
      assert.true(
        alert.calledOnceWithExactly(
          i18n("form_templates.upload_field.type_and_extension_required", {
            types: "image/*",
            extensions: ".png",
          })
        ),
        "the error describes both requirements"
      );
    });

    test("shows the unavailable message for an unrestricted field when the site disables uploads", async function (assert) {
      this.siteSettings.authorized_extensions = "";
      this.siteSettings.authorized_extensions_for_staff = "";

      await render(
        <template><FormUpload @id="report" @onChange={{noop}} /></template>
      );

      assert.dom("input[type=file]").doesNotExist("the picker is hidden");
      assert
        .dom(".form-template-field__upload-unavailable")
        .hasText(
          i18n("post.errors.no_uploads_authorized"),
          "the field explains why"
        );
    });

    test("renders a picker when the field has no attributes", async function (assert) {
      await render(
        <template><FormUpload @id="report" @onChange={{noop}} /></template>
      );
      assert.dom("input[type=file]").exists();
    });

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

      assert.dom("textarea[name='test-upload']").hasAttribute("required");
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

      assert
        .dom("textarea[name='test-upload']")
        .doesNotHaveAttribute("required");
    });
  }
);
