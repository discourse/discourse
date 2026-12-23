import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import PreferenceCategories from "discourse/components/user-preferences/categories";
import Category from "discourse/models/category";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

module(
  "Integration | ui-kit | select | category migration details",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("notification preferences exclude other held records and keep their own records", async function (assert) {
      const watched = Category.findById(1);
      const tracked = Category.findById(2);
      const added = Category.findById(3);
      const model = {
        watchedCategories: [watched],
        trackedCategories: [tracked],
        watchedFirstPostCategories: [],
        mutedCategories: [],
      };
      const selected = [watched, tracked];
      await render(
        <template>
          <PreferenceCategories
            @model={{model}}
            @selectedCategories={{selected}}
            @siteSettings={{this.siteSettings}}
          />
        </template>
      );
      const picker = dSelect(
        ".tracking-controls__watched-categories .d-select"
      );
      await picker.open();
      assert
        .dSelect(picker)
        .hasOption(watched.id, "the current field retains its category")
        .hasNoOption(tracked.id, "another field's category is excluded");
      await picker.select(added.id);
      assert.deepEqual(
        model.watchedCategories,
        [watched, added],
        "the callback stores category records"
      );
    });
  }
);
