import {
  click,
  fillIn,
  find,
  render,
  settled,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import FormTemplateTranslations from "discourse/admin/components/form-template/translations";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

module(
  "Integration | Component | Admin | FormTemplateTranslations",
  function (hooks) {
    setupRenderingTest(hooks);

    test("locks the editor while saving translations", async function (assert) {
      this.siteSettings.content_localization_enabled = true;
      this.siteSettings.available_locales = [
        { value: "en", name: "English" },
        { value: "fr", name: "French" },
      ];
      this.model = { id: 1, locale: "en" };
      const path = "/admin/customize/form-templates/1/translations.json";
      const entries = [
        { key: "name", kind: "name", source: "Report", translation: "" },
        {
          key: "label",
          kind: "label",
          field_id: "steps",
          source: "Steps",
          translation: "",
        },
      ];
      pretender.get(path, () =>
        response({ locales: {}, revision: "rev", entries })
      );
      let pendingRequest;
      pretender.put(
        path,
        (request) => {
          pendingRequest = request;
          return response({
            revision: "rev",
            status: "missing",
            entries: [{ ...entries[0], translation: "Rapport" }, entries[1]],
          });
        },
        true
      );

      await render(
        <template><FormTemplateTranslations @model={{this.model}} /></template>
      );
      const chooser = selectKit("#form-template-translation-locale");
      await chooser.expand();
      await chooser.selectRowByValue("fr");
      await fillIn("textarea[name='name']", "Rapport");
      const saving = click("button[type='submit']");
      await waitUntil(() => pendingRequest);
      assert.dom("textarea[name='label']").isDisabled();
      pretender.resolve(pendingRequest);
      await saving;
      await settled();
      assert.dom("textarea[name='name']").hasValue("Rapport");
      assert.dom("textarea[name='label']").isNotDisabled();
    });

    test("keeps unsaved translations when the author cancels a language change", async function (assert) {
      this.siteSettings.content_localization_enabled = true;
      this.siteSettings.available_locales = [
        { value: "en", name: "English" },
        { value: "fr", name: "French" },
        { value: "de", name: "German" },
      ];
      this.model = { id: 1, locale: "en" };
      pretender.get("/admin/customize/form-templates/1/translations.json", () =>
        response({
          locales: {},
          revision: "rev",
          entries: [
            { key: "name", kind: "name", source: "Report", translation: "" },
          ],
        })
      );
      await render(
        <template>
          <DialogHolder />
          <FormTemplateTranslations @model={{this.model}} />
        </template>
      );
      const chooser = selectKit("#form-template-translation-locale");
      await chooser.expand();
      await chooser.selectRowByValue("fr");
      await fillIn("textarea[name='name']", "Rapport");
      await chooser.expand();
      await chooser.selectRowByValue("de");
      await click(".dialog-footer .btn-default");
      assert.dom("textarea[name='name']").hasValue("Rapport");
      assert.strictEqual(chooser.header().value(), "fr");
    });

    test("ignores an older response for the selected language", async function (assert) {
      this.siteSettings.content_localization_enabled = true;
      this.siteSettings.available_locales = [
        { value: "en", name: "English" },
        { value: "fr", name: "French" },
        { value: "de", name: "German" },
      ];
      this.model = { id: 1, locale: "en" };
      const path = "/admin/customize/form-templates/1/translations.json";
      pretender.get(path, () => response({ locales: {} }));
      await render(
        <template><FormTemplateTranslations @model={{this.model}} /></template>
      );

      const requests = [];
      pretender.get(
        path,
        (request) => {
          requests.push(request);
          return response({
            locales: {},
            revision: "rev",
            entries: [
              {
                key: "name",
                kind: "name",
                source: "Report",
                translation: `Response ${requests.length}`,
              },
            ],
          });
        },
        true
      );
      const actions = [];
      for (const [index, locale] of ["fr", "de", "fr"].entries()) {
        actions.push(
          click("#form-template-translation-locale .select-kit-header")
        );
        const row = `.select-kit-row[data-value='${locale}']`;
        await waitFor(row);
        actions.push(click(row));
        await waitUntil(() => requests.length === index + 1);
      }
      pretender.resolve(requests[2]);
      await waitUntil(
        () => find("textarea[name='name']")?.value === "Response 3"
      );
      actions.push(fillIn("textarea[name='name']", "Rapport"));
      await waitUntil(() => find("textarea[name='name']")?.value === "Rapport");
      pretender.resolve(requests[0]);
      pretender.resolve(requests[1]);
      await Promise.all(actions);
      assert.dom("textarea[name='name']").hasValue("Rapport");
    });
  }
);
