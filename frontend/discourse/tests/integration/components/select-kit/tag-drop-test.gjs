import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { defaultRenderTag, replaceTagRenderer } from "discourse/lib/render-tag";
import TagDrop from "discourse/select-kit/components/tag-drop";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | SelectKit | TagDrop", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.subject = selectKit();

    this.site.top_tags = [
      { id: 1, name: "jeff" },
      { id: 2, name: "neil" },
      { id: 3, name: "arpit" },
      { id: 4, name: "régis" },
    ];

    pretender.get("/tags/filter/search", (params) => {
      if (params.queryParams.q === "dav") {
        return response({
          results: [{ id: 123, name: "David", count: 2, pm_only: false }],
        });
      }
    });
  });

  test("default", async function (assert) {
    const categories = this.site.categoriesList;
    const category = categories.find((item) => item.id === 2);

    await render(
      <template>
        <TagDrop
          @currentCategory={{category}}
          @options={{hash}}
          @tag={{hash id=1 name="jeff"}}
        />
      </template>
    );

    await this.subject.expand();

    const content = this.subject.displayedContent();

    assert.strictEqual(
      content[0].name,
      i18n("tagging.selector_remove_filter"),
      "has the correct label for removing the tag filter"
    );
    assert.strictEqual(
      content[1].name,
      i18n("tagging.selector_no_tags"),
      "has the translated label for no-tags"
    );

    await this.subject.fillInFilter("dav");

    assert
      .dom(this.subject.rows()[0])
      .hasText(
        "David",
        "has no tag count when filtering in a category context"
      );
  });

  test("default global (no category)", async function (assert) {
    await render(<template><TagDrop /></template>);

    await this.subject.expand();
    await this.subject.fillInFilter("dav");

    assert.dom(this.subject.rows()[0]).hasText("David x2", "has the tag count");
  });

  test("lists the site's top tags without their counts or descriptions", async function (assert) {
    this.site.top_tags = [
      { id: 1, name: "jeff", count: 5, description: "Loud music" },
    ];
    const rendered = [];
    replaceTagRenderer((tag, params) => {
      rendered.push({ count: params?.count, description: params?.description });
      return defaultRenderTag(tag, params);
    });

    try {
      await render(<template><TagDrop /></template>);
      await this.subject.expand();
    } finally {
      replaceTagRenderer(defaultRenderTag);
    }

    assert.dom(this.subject.rowByName("jeff").el()).hasText("jeff");
    assert.deepEqual(
      rendered,
      [{ count: undefined, description: undefined }],
      "the tag renderer gets neither"
    );
  });

  test("default global (no category, max tags)", async function (assert) {
    this.siteSettings.max_tags_in_filter_list = 3;
    await render(<template><TagDrop /></template>);

    await this.subject.expand();
    assert.dom(".filter-for-more").exists("has the 'filter for more' note");

    await this.subject.fillInFilter("dav");
    assert
      .dom(".filter-for-more")
      .doesNotExist("does not have the 'filter for more' note");
  });

  test("sorts tags alphabetically when setting enabled", async function (assert) {
    this.siteSettings.tags_sort_alphabetically = true;
    this.site.top_tags = [
      { id: 1, name: "zebra" },
      { id: 2, name: "apple" },
      { id: 3, name: "banana" },
    ];

    await render(<template><TagDrop /></template>);
    await this.subject.expand();

    const content = this.subject.displayedContent();
    // first item is "no tags" shortcut
    assert.strictEqual(content[1].name, "apple");
    assert.strictEqual(content[2].name, "banana");
    assert.strictEqual(content[3].name, "zebra");
  });

  test("preserves tag order when alphabetical sorting disabled", async function (assert) {
    this.siteSettings.tags_sort_alphabetically = false;
    this.site.top_tags = [
      { id: 1, name: "zebra" },
      { id: 2, name: "apple" },
      { id: 3, name: "banana" },
    ];

    await render(<template><TagDrop /></template>);
    await this.subject.expand();

    const content = this.subject.displayedContent();
    // first item is "no tags" shortcut
    assert.strictEqual(content[1].name, "zebra");
    assert.strictEqual(content[2].name, "apple");
    assert.strictEqual(content[3].name, "banana");
  });
});
