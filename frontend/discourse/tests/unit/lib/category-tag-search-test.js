import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  resetCategoryTagSearchCache,
  search,
} from "discourse/lib/category-tag-search";
import Category from "discourse/models/category";
import Site from "discourse/models/site";

module("Unit | Lib | category-tag-search", function (hooks) {
  setupTest(hooks);
  hooks.beforeEach(resetCategoryTagSearchCache);
  hooks.afterEach(resetCategoryTagSearchCache);

  test("cache distinguishes category scopes", function (assert) {
    const categories = [101, 102].map((id) =>
      Site.current().updateCategory({
        id,
        name: `Board ${id}`,
        slug: `board-${id}`,
      })
    );
    sinon.stub(Category, "listByActivity").returns(categories);
    const settings = { tagging_enabled: false };
    assert.deepEqual(
      search("board", settings).map((result) => result.model.id),
      [101, 102],
      "unscoped results"
    );
    assert.deepEqual(
      search("board", settings, { selectCategoryIds: [102] }).map(
        (result) => result.model.id
      ),
      [102],
      "scoped results"
    );
    assert.deepEqual(
      search("board", settings, { selectCategoryIds: [] }),
      [],
      "empty scope has a separate cache entry"
    );
    assert.deepEqual(
      search("board", settings).map((result) => result.model.id),
      [101, 102],
      "unscoped cache is unchanged"
    );
  });

  for (const selectCategoryIds of [[102], []]) {
    test(`cache distinguishes literal terms from scope ${JSON.stringify(selectCategoryIds)}`, function (assert) {
      const literalTerm = `board|${selectCategoryIds.join(",")}`;
      const categories = [
        { id: 101, name: literalTerm, slug: "literal" },
        { id: 102, name: "Board", slug: "board" },
      ].map((category) => Site.current().updateCategory(category));
      sinon.stub(Category, "listByActivity").returns(categories);
      const settings = { tagging_enabled: false };

      assert.deepEqual(
        search(literalTerm, settings).map((result) => result.model.id),
        [101],
        "literal term has its own results"
      );
      assert.deepEqual(
        search("board", settings, { selectCategoryIds }).map(
          (result) => result.model.id
        ),
        selectCategoryIds,
        "scoped lookup does not reuse the literal term's cache entry"
      );
      assert.deepEqual(
        search(literalTerm, settings).map((result) => result.model.id),
        [101],
        "literal cache remains unchanged"
      );
    });
  }
});
