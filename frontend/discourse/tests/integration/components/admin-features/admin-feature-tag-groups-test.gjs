import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminFeatureTagGroups from "discourse/admin/components/admin-feature-tag-groups";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminFeatureTagGroups", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.tagging_enabled = true;
    pretender.get("/tag_groups", () =>
      response({
        tag_groups: [
          { id: 1, name: "Colors", tag_names: ["red"], permissions: {} },
        ],
      })
    );
  });

  test("edits a tag group in place", async function (assert) {
    await render(<template><AdminFeatureTagGroups /></template>);

    assert.dom(".admin-feature-tag-groups__group").hasText("Colors");
    assert.dom(".tag-group-content").doesNotExist();

    await click(".admin-feature-tag-groups__group");
    assert.dom(".tag-group-content .group-name").exists();

    await click(".d-page-subheader__actions .admin-feature-tag-groups__new");
    assert
      .dom(".tag-group-content h3")
      .hasText(i18n("tagging.groups.new_title"));
  });

  test("says so when tag groups can't load", async function (assert) {
    pretender.get("/tag_groups", () => response(500, {}));
    const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");
    await render(<template><AdminFeatureTagGroups /></template>);

    assert.true(alert.calledOnce);
  });

  // parity: tag-groups.empty-state
  test("without tag groups, says what they are for", async function (assert) {
    pretender.get("/tag_groups", () => response({ tag_groups: [] }));
    await render(<template><AdminFeatureTagGroups /></template>);

    assert.dom(".tag-groups-sidebar").doesNotExist();
    assert
      .dom(".admin-feature-tag-groups__empty [data-test-title]")
      .hasText(i18n("tagging.groups.about_heading_empty"));

    await click(".d-page-subheader__actions .admin-feature-tag-groups__new");
    assert.dom(".admin-feature-tag-groups__empty").doesNotExist();
    assert
      .dom(".tag-group-content h3")
      .hasText(i18n("tagging.groups.new_title"));
  });

  test("says when tagging is off", async function (assert) {
    this.siteSettings.tagging_enabled = false;
    await render(<template><AdminFeatureTagGroups /></template>);

    assert.dom(".admin-feature-tag-groups .alert").exists();
  });
});
