import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import ChatModalCreateChannel from "discourse/plugins/chat/discourse/components/chat/modal/create-channel";

const closeModal = () => {};

module("Component | ChatModalCreateChannel", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.chat_enabled = true;
    this.siteSettings.max_chat_auto_joined_users = 50;
    this.currentUser.setProperties({
      admin: false,
      moderator: false,
      trust_level: 1,
      has_chat_enabled: true,
    });
  });

  test("offers a category manager only their categories and no staff options", async function (assert) {
    this.currentUser.set("managed_chat_category_ids", [1]);
    // Flagged after the page loaded, as when the user just created it.
    this.site.categories
      .find(({ id }) => id === 3)
      .set("can_create_chat_channel", true);

    let payload;
    pretender.post("/chat/api/channels", (request) => {
      payload = new URLSearchParams(request.requestBody);
      return response(500, { errors: ["stop"] });
    });

    await render(
      <template>
        <ChatModalCreateChannel @closeModal={{closeModal}} @inline={{true}} />
      </template>
    );

    assert.dom("[name='auto_join_users']").doesNotExist();
    assert.dom("[name='threading_enabled']").doesNotExist();
    assert.dom(".chat-modal-create-channel__hint").doesNotExist();

    const chooser = selectKit(".category-chooser");
    await chooser.expand();
    assert.deepEqual(
      chooser
        .displayedContent()
        .map(({ id }) => Number(id))
        .sort(),
      [1, 3],
      "only managed categories are listed"
    );

    await chooser.selectRowByValue(1);
    await fillIn("[name='name']", "Team");
    await click(".create");

    assert.strictEqual(payload.get("channel[chatable_id]"), "1");
    assert.strictEqual(payload.get("channel[name]"), "Team");
    assert.strictEqual(payload.get("channel[auto_join_users]"), "false");
    assert.strictEqual(payload.get("channel[threading_enabled]"), "false");
  });

  test("scopes the new select control to the managed categories", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.currentUser.set("managed_chat_category_ids", [1, 3]);

    await render(
      <template>
        <ChatModalCreateChannel @closeModal={{closeModal}} @inline={{true}} />
      </template>
    );

    const select = dSelect("[data-name='chatable_id'] .d-select");
    await select.open();
    assert.deepEqual(
      select
        .options()
        .map(({ value }) => Number(value))
        .sort(),
      [1, 3]
    );
  });

  test("loads managed categories the site doesn't have yet", async function (assert) {
    this.site.set("lazy_load_categories", true);
    this.currentUser.set("managed_chat_category_ids", [9001]);
    const records = {
      9001: {
        id: 9001,
        name: "Child space",
        slug: "child",
        parent_category_id: 9000,
      },
      9000: { id: 9000, name: "Parent space", slug: "parent" },
    };
    pretender.get("/categories/find", (request) =>
      response({
        categories: request.queryParams.ids.map((id) => ({ ...records[id] })),
      })
    );

    await render(
      <template>
        <ChatModalCreateChannel @closeModal={{closeModal}} @inline={{true}} />
      </template>
    );

    const chooser = selectKit(".category-chooser");
    await chooser.expand();
    assert.deepEqual(
      chooser.displayedContent().map(({ id }) => Number(id)),
      [9001],
      "the parent is loaded but not offered"
    );
  });

  test("keeps every category and the staff options for staff", async function (assert) {
    this.currentUser.set("admin", true);

    await render(
      <template>
        <ChatModalCreateChannel @closeModal={{closeModal}} @inline={{true}} />
      </template>
    );

    assert.dom("[name='auto_join_users']").exists();
    assert.dom("[name='threading_enabled']").exists();
    assert.dom(".chat-modal-create-channel__hint").exists();

    const chooser = selectKit(".category-chooser");
    await chooser.expand();
    assert.true(
      chooser.displayedContent().length > 2,
      "the list isn't limited to managed categories"
    );
  });
});
