import { getOwner } from "@ember/owner";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import WebhooksForm from "discourse/admin/components/admin-config-areas/webhooks-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

module(
  "Integration | Component | WebhooksForm | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;

      pretender.get("/admin/api/web_hooks", () =>
        response({
          web_hooks: [],
          extras: {
            grouped_event_types: {},
            default_event_types: [],
            content_types: [],
            delivery_statuses: [],
          },
        })
      );
    });

    // parity: webhooks.group-filter
    test("filters the webhook by the groups picked", async function (assert) {
      const webhook = getOwner(this)
        .lookup("service:store")
        .createRecord("web-hook", { group_names: ["staff"] });

      await render(<template><WebhooksForm @webhook={{webhook}} /></template>);

      const groups = dSelect("[data-name='group_names'] .d-select");
      assert.dSelect(groups).hasChips(["staff"], "the saved groups are held");

      await groups.open();
      assert
        .dSelect(groups)
        .hasNoOption("everyone", "the everyone group isn't offered");
      assert
        .dSelect(groups)
        .hasNoOption(
          "anonymous_users",
          "pseudogroups have no members to match, so they aren't offered"
        );
      assert.dSelect(groups).hasNoOption("logged_in_users");

      await groups.select("custom_group");
      assert
        .dSelect(groups)
        .hasChips(["staff", "custom_group"], "the groups are held by name");
    });
  }
);
