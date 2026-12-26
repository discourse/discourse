import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasAboutYourOrganization from "discourse/admin/components/admin-config-area-cards/about/your-organization";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | AdminConfigAreaCards | About | YourOrganization",
  function (hooks) {
    setupRenderingTest(hooks);

    test("with @form, renders settings fields of that form", async function (assert) {
      const data = { company_name: "ACME" };

      await render(
        <template>
          <Form @data={{data}} as |form|>
            <AdminConfigAreasAboutYourOrganization @form={{form}} />
          </Form>
        </template>
      );

      assert.dom("[data-name='company_name']").exists("company_name field");
      assert.dom("[data-name='company_url']").exists("company_url field");
      assert.form().field("company_name").hasValue("ACME");
      assert
        .dom("[data-name='companyName']")
        .doesNotExist("no own field names");
      assert.dom("form").exists({ count: 1 }, "no form of its own");
      assert.dom(".form-kit__button.btn-primary").doesNotExist("no Update");
    });

    test("without @form, its own form and Update button as before", async function (assert) {
      const yourOrganization = {
        companyName: { value: "ACME" },
        companyURL: { value: "" },
      };

      await render(
        <template>
          <AdminConfigAreasAboutYourOrganization
            @isDefaultLocale={{true}}
            @setGlobalSavingStatus={{noop}}
            @yourOrganization={{yourOrganization}}
          />
        </template>
      );

      assert.form().field("companyName").hasValue("ACME");
      assert.dom("[data-name='company_name']").doesNotExist("no setting names");
      assert.dom(".form-kit__button.btn-primary").exists("Update");
    });
  }
);

function noop() {}
