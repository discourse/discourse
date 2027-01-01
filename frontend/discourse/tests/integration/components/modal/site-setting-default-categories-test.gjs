import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import SiteSettingDefaultCategories from "discourse/admin/components/modal/site-setting-default-categories";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | Modal | SiteSettingDefaultCategories",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: settings.backfill.modal
    test("asks whether to change the people already here", async function (assert) {
      const answers = [];
      const modal = this.owner.lookup("service:modal");
      await render(<template><ModalContainer /></template>);

      for (const button of [".btn-primary", ".btn-default", ".modal-close"]) {
        modal.show(SiteSettingDefaultCategories, {
          model: {
            siteSetting: { count: 12, key: "default email digest frequency" },
            setUpdateExistingUsers: (value) => answers.push(value),
          },
        });
        await settled();

        assert.dom(".d-modal__body").hasText(
          i18n("admin.site_settings.default_categories.modal_description", {
            count: 12,
          })
        );
        await click(`.d-modal ${button}`);
      }

      assert.deepEqual(answers, [true, false, false]);
      assert.dom(".d-modal").doesNotExist();
    });
  }
);
