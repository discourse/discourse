import { fillIn, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Config areas - Themes", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/admin/config/customize/themes", () => {
      return helper.response({ themes: [] });
    });
  });

  // parity: themes.list.filter
  test("a long list can be searched and narrowed to what users can pick", async function (assert) {
    pretender.get("/admin/config/customize/themes", () =>
      response({
        themes: Array.from({ length: 9 }, (_, i) => ({
          id: i + 1,
          name: `Theme ${i + 1}`,
          user_selectable: i < 2,
        })),
      })
    );
    await visit("/admin/config/customize/themes");
    assert.dom(".theme-card").exists({ count: 9 });

    await fillIn(".d-filter-controls__input", "theme 9");
    assert.dom(".theme-card").exists({ count: 1 });

    await fillIn(".d-filter-controls__input", "");
    await select(".d-filter-controls__dropdown", "user_selectable");
    assert.dom(".theme-card").exists({ count: 2 });
  });

  // parity: themes.list.plugin-outlets
  test("admin-themes-grid-additional-cards plugin outlet", async function (assert) {
    withPluginApi((api) => {
      api.renderInOutlet(
        "admin-themes-grid-additional-cards",
        <template>
          <@AdminConfigAreaCardComponent class="my-test-card">
            <:content>
              Hello, this is a test card.
            </:content>
          </@AdminConfigAreaCardComponent>
        </template>
      );
    });

    await visit("/admin/config/customize/themes");
    assert
      .dom(".my-test-card")
      .hasText(
        "Hello, this is a test card.",
        "the custom card is rendered correctly"
      );
  });

  // parity: themes.list.plugin-outlets
  test("admin-config-area-themes-new-button plugin outlet", async function (assert) {
    withPluginApi((api) => {
      api.renderInOutlet(
        "admin-config-area-themes-new-button",
        <template>
          <@actions.Primary
            class="my-custom-button"
            @translatedLabel="Hello world"
          />
        </template>
      );
    });

    await visit("/admin/config/customize/themes");
    assert
      .dom(".d-page-subheader .my-custom-button")
      .exists("the custom button is rendered in the subheader actions list");
    assert
      .dom(".d-page-subheader .btn")
      .exists(
        { count: 1 },
        "the default button is replaced by the custom button"
      );
  });
});
