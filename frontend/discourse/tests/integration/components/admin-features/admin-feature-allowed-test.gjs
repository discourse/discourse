import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureAllowed from "discourse/admin/components/admin-feature-allowed";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminFeatureAllowed", function (hooks) {
  setupRenderingTest(hooks);

  test("renders the page only with every permission", async function (assert) {
    this.currentUser.setProperties({ can_see_ip: true, can_see_emails: false });

    await render(
      <template>
        <AdminFeatureAllowed @permissions={{array "can_see_ip"}}>
          <span class="page" />
        </AdminFeatureAllowed>
      </template>
    );
    assert.dom(".page").exists();

    await render(
      <template>
        <AdminFeatureAllowed
          @permissions={{array "can_see_ip" "can_see_emails"}}
        >
          <span class="page" />
        </AdminFeatureAllowed>
      </template>
    );
    assert.dom(".page").doesNotExist();
    assert
      .dom(".admin-feature-tab__not-allowed .empty-state__title")
      .hasText(i18n("admin.new_navigation.tab.not_allowed"));
  });
});
