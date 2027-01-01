import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasAboutGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/general-settings";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const SETTING_FIELDS = [
  "title",
  "site_description",
  "extended_site_description",
  "short_site_description",
  "about_banner_image",
];

module(
  "Integration | Component | AdminConfigAreaCards | About | GeneralSettings",
  function (hooks) {
    setupRenderingTest(hooks);

    test("with @form, renders settings fields of that form", async function (assert) {
      const data = {
        title: "My community",
        site_description: "A summary",
        short_site_description: "Our title",
      };

      await render(
        <template>
          <Form @data={{data}} as |form|>
            <AdminConfigAreasAboutGeneralSettings
              @form={{form}}
              @isDefaultLocale={{true}}
            />
          </Form>
        </template>
      );

      for (const name of SETTING_FIELDS) {
        assert.dom(`[data-name='${name}']`).exists(`${name} field`);
      }
      assert.form().field("title").hasValue("My community");
      assert.form().field("site_description").hasValue("A summary");
      assert.form().field("short_site_description").hasValue("Our title");
      assert.dom("[data-name='name']").doesNotExist("no own field names");
      assert.dom("form").exists({ count: 1 }, "no form of its own");
      assert.dom(".form-kit__button.btn-primary").doesNotExist("no Update");
    });

    test("with @form in another locale, only the translatable fields", async function (assert) {
      await render(
        <template>
          <Form @data={{hash}} as |form|>
            <AdminConfigAreasAboutGeneralSettings
              @form={{form}}
              @isDefaultLocale={{false}}
            />
          </Form>
        </template>
      );

      assert.dom("[data-name='title']").exists();
      assert.dom("[data-name='extended_site_description']").exists();
      assert.dom("[data-name='short_site_description']").doesNotExist();
      assert.dom("[data-name='about_banner_image']").doesNotExist();
    });

    test("without @form, its own form and Update button as before", async function (assert) {
      const generalSettings = {
        title: { value: "My community" },
        siteDescription: { value: "A summary" },
        extendedSiteDescription: { value: "" },
        communityTitle: { value: "Our title" },
        aboutBannerImage: { value: null },
      };

      await render(
        <template>
          <AdminConfigAreasAboutGeneralSettings
            @generalSettings={{generalSettings}}
            @isDefaultLocale={{true}}
            @setGlobalSavingStatus={{noop}}
          />
        </template>
      );

      assert.form().field("name").hasValue("My community");
      assert.form().field("summary").hasValue("A summary");
      assert.form().field("communityTitle").hasValue("Our title");
      assert.dom("[data-name='title']").doesNotExist("no setting names");
      assert.dom(".form-kit__button.btn-primary").exists("Update");
    });
  }
);

const hash = {};
function noop() {}
