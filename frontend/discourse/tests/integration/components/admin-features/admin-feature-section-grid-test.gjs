import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureSectionGrid from "discourse/admin/components/admin-feature-section-grid";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const tabs = [{ id: "settings", hasSettings: true }];
const items = [
  { id: "review", name: "Review", icon: "flag", moderator: true, tabs },
  { id: "spam", name: "Spam", icon: "ban", tabs },
  {
    id: "users",
    name: "Users",
    icon: "users",
    moderator: true,
    shortcut: true,
    canonicalItem: "users",
    canonicalSection: "people",
    canonicalSectionName: "People",
  },
];

module("Integration | Component | AdminFeatureSectionGrid", function (hooks) {
  setupRenderingTest(hooks);

  const renderFor = (owner, user, sectionId) => {
    owner.lookup("service:current-user").setProperties(user);
    return render(
      <template>
        <AdminFeatureSectionGrid @items={{items}} @sectionId={{sectionId}} />
      </template>
    );
  };

  test("admins see Moderation split by who can use it", async function (assert) {
    await renderFor(this.owner, { admin: true }, "moderation");

    assert
      .dom("[data-feature-group='moderators'] [data-feature-id]")
      .exists({ count: 2 }, "own features and shortcuts");
    assert
      .dom("[data-feature-group='admins'] [data-feature-id='spam']")
      .exists();
    assert.dom(".admin-feature-list__note").exists();
  });

  test("other sections and moderators get one grid", async function (assert) {
    await renderFor(this.owner, { admin: true }, "people");
    assert.dom("[data-feature-group]").doesNotExist("another section");

    await renderFor(
      this.owner,
      { admin: false, moderator: true },
      "moderation"
    );
    assert.dom("[data-feature-group]").doesNotExist("a moderator");
    assert.dom("[data-feature-id]").exists({ count: 3 });
  });
});
