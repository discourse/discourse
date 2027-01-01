import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const SETTING_FIELDS = [
  "community_owner",
  "contact_email",
  "contact_url",
  "site_contact_username",
  "site_contact_group_name",
];

module(
  "Integration | Component | AdminConfigAreaCards | About | ContactInformation",
  function (hooks) {
    setupRenderingTest(hooks);

    test("with @form, renders settings fields of that form", async function (assert) {
      const data = {
        community_owner: "Owner",
        contact_email: "owner@example.com",
        contact_url: "https://example.com/contact",
      };

      await render(
        <template>
          <Form @data={{data}} as |form|>
            <AdminConfigAreasAboutContactInformation @form={{form}} />
          </Form>
        </template>
      );

      for (const name of SETTING_FIELDS) {
        assert.dom(`[data-name='${name}']`).exists(`${name} field`);
      }
      assert.form().field("community_owner").hasValue("Owner");
      assert.form().field("contact_email").hasValue("owner@example.com");
      assert
        .dom("[data-name='communityOwner']")
        .doesNotExist("no own field names");
      assert.dom("form").exists({ count: 1 }, "no form of its own");
      assert.dom(".form-kit__button.btn-primary").doesNotExist("no Update");
    });

    test("without @form, its own form and Update button as before", async function (assert) {
      const contactInformation = {
        communityOwner: { value: "Owner" },
        contactEmail: { value: "owner@example.com" },
        contactURL: { value: "https://example.com/contact" },
        contactUsername: { value: "" },
        contactGroupName: { value: "" },
      };

      await render(
        <template>
          <AdminConfigAreasAboutContactInformation
            @contactInformation={{contactInformation}}
            @isDefaultLocale={{true}}
            @setGlobalSavingStatus={{noop}}
          />
        </template>
      );

      assert.form().field("communityOwner").hasValue("Owner");
      assert.form().field("contactEmail").hasValue("owner@example.com");
      assert
        .dom("[data-name='community_owner']")
        .doesNotExist("no setting names");
      assert.dom(".form-kit__button.btn-primary").exists("Update");
    });
  }
);

function noop() {}
