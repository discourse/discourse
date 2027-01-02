import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreaCardSection from "discourse/admin/components/admin-config-area-card-section";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | AdminConfigAreaCardSection",
  function (hooks) {
    setupRenderingTest(hooks);

    test("renders admin config area card section without toggle icon", async function (assert) {
      await render(
        <template>
          <AdminConfigAreaCardSection @heading="test heading"><:content
            >test</:content></AdminConfigAreaCardSection>
        </template>
      );

      assert
        .dom(".admin-config-area-card-section__title")
        .hasText("test heading");
      assert.dom(".admin-config-area-card-section__content").exists();
      assert
        .dom(".admin-config-area-card-section__header-wrapper.collapsable")
        .doesNotExist();
      assert
        .dom(".admin-config-area-card-section__header-wrapper")
        .doesNotHaveAttribute("role");
      assert
        .dom(".admin-config-area-card-section__header-wrapper svg")
        .doesNotExist();
    });

    test("renders admin config area card section with toggle icon", async function (assert) {
      await render(
        <template>
          <AdminConfigAreaCardSection
            @collapsable={{true}}
            @heading="test heading"
          ><:content>test</:content></AdminConfigAreaCardSection>
        </template>
      );

      assert
        .dom(".admin-config-area-card-section__title")
        .hasText("test heading");
      assert.dom(".admin-config-area-card-section__content").hasText("test");
      assert
        .dom(".admin-config-area-card-section__header-wrapper svg")
        .exists();
      assert
        .dom(".admin-config-area-card-section__header-wrapper.collapsable")
        .exists();
      assert
        .dom(".admin-config-area-card-section__header-wrapper")
        .hasAttribute("role", "button");

      await click(
        ".admin-config-area-card-section__header-wrapper.collapsable"
      );
      assert.dom(".admin-config-area-card-section__content").doesNotExist();

      await click(
        ".admin-config-area-card-section__header-wrapper.collapsable"
      );
      assert.dom(".admin-config-area-card-section__content").exists();
    });

    test("renders admin config area card section with toggle icon and collapsed by default", async function (assert) {
      await render(
        <template>
          <AdminConfigAreaCardSection
            @collapsable={{true}}
            @collapsed={{true}}
            @heading="test heading"
          ><:content>test</:content></AdminConfigAreaCardSection>
        </template>
      );

      assert.dom(".admin-config-area-card-section__title").exists();
      assert
        .dom(".admin-config-area-card-section__header-wrapper svg")
        .exists();
      assert.dom(".admin-config-area-card-section__content").doesNotExist();
    });
  }
);
