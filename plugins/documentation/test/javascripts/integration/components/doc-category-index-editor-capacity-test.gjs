import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import DocCategoryIndexEditor from "discourse/plugins/documentation/discourse/components/doc-category-index-editor";
import {
  MAX_LINKS_PER_SECTION,
  MAX_SECTIONS,
} from "discourse/plugins/documentation/discourse/lib/constants";

const PREFIX = "documentation.category_settings.sidebar_structure_editor";

function links(count) {
  return Array.from({ length: count }, (_, index) => ({
    text: `Link ${index}`,
    href: `/link-${index}`,
  }));
}

async function renderEditor(data, { category, transientData } = {}) {
  let editor;
  const capture = (instance) => (editor = instance);
  await render(
    <template>
      <DocCategoryIndexEditor
        @category={{category}}
        @categoryId={{1}}
        @indexData={{data}}
        @onRegisterEditor={{capture}}
        @transientData={{transientData}}
      />
    </template>
  );
  return editor;
}

module(
  "Integration | Component | doc-category-index-editor | capacity",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(() => {
      pretender.post("/doc-categories/indexes/1/unindexed_topics", () =>
        response({ topics: [], total_count: 0, page: 0, per_page: 50 })
      );
    });

    test("section additions stop at the limit and resume when a section is removed", async function (assert) {
      const editor = await renderEditor(
        Array.from({ length: MAX_SECTIONS }, (_, index) => ({
          text: `Section ${index}`,
          links: links(1),
        }))
      );

      assert.dom(".doc-category-index-editor__footer button").isDisabled();
      assert
        .dom(
          ".doc-category-index-editor__footer .doc-category-index-editor__capacity-message"
        )
        .hasText(i18n(`${PREFIX}.section_limit`, { count: MAX_SECTIONS }));
      editor.addSection();
      assert.strictEqual(editor.sections.length, MAX_SECTIONS);

      editor.sections.pop();
      await settled();
      assert.dom(".doc-category-index-editor__footer button").isEnabled();
      await click(".doc-category-index-editor__footer button");
      assert.strictEqual(editor.sections.length, MAX_SECTIONS);
    });

    test("topic and manual-link additions stop at the link limit", async function (assert) {
      const editor = await renderEditor([
        { text: "Full", links: links(MAX_LINKS_PER_SECTION) },
      ]);
      const menu = ".section-add-menu-trigger";
      const topic =
        ".section-add-menu-content .doc-category-index-editor__add-topic";
      const link =
        ".section-add-menu-content .doc-category-index-editor__add-link";
      assert
        .dom(
          ".doc-category-index-editor__section-actions .doc-category-index-editor__capacity-message"
        )
        .hasText(
          i18n(`${PREFIX}.link_limit`, { count: MAX_LINKS_PER_SECTION })
        );
      await click(menu);
      assert.dom(topic, document).isDisabled();
      assert.dom(link, document).isDisabled();

      editor.sections[0].items.pop();
      await settled();
      assert.dom(topic, document).isEnabled();
      assert.dom(link, document).isEnabled();
      await click(link);
      assert.strictEqual(
        editor.sections[0].items.length,
        MAX_LINKS_PER_SECTION
      );
      await click(menu);
      assert.dom(topic, document).isDisabled();
      assert.dom(link, document).isDisabled();
    });

    test("a batch move refuses overflow atomically but permits reordering a full section", async function (assert) {
      const editor = await renderEditor([
        { text: "Source", links: links(2) },
        { text: "Destination", links: links(MAX_LINKS_PER_SECTION) },
      ]);
      const [source, destination] = editor.sections;
      const original = [...destination.items];
      editor.selectedItems.add(source.items[0]);
      editor.selectedItems.add(destination.items[0]);
      editor.batchReorderItems(null, destination, false);
      await settled();
      assert.strictEqual(
        source.items.length,
        2,
        "refused move preserves the source"
      );
      assert.deepEqual(
        [...destination.items],
        original,
        "refused move preserves the destination order"
      );
      assert.strictEqual(
        editor.selectedItems.size,
        2,
        "selection remains available for another destination"
      );
      assert.false(editor.hasPendingChanges);

      destination.items.pop();
      editor.batchReorderItems(null, destination, false);
      await settled();
      assert.strictEqual(source.items.length, 1);
      assert.strictEqual(
        destination.items.length,
        MAX_LINKS_PER_SECTION,
        "only incoming links consume capacity"
      );

      editor.selectedItems.clear();
      const first = destination.items[0];
      editor.selectedItems.add(first);
      editor.batchReorderItems(null, destination, false);
      await settled();
      assert.strictEqual(
        destination.items.at(-1),
        first,
        "reordering at capacity remains allowed"
      );
      assert.strictEqual(destination.items.length, MAX_LINKS_PER_SECTION);
    });

    test("hidden links occupy slots for adding, reviewing, and moving topics", async function (assert) {
      const editor = await renderEditor(
        [
          { id: 10, text: "Guides", links: links(1) },
          { id: 11, text: "Source", links: links(1) },
        ],
        {
          category: {
            doc_index_hidden_link_counts: { 10: MAX_LINKS_PER_SECTION - 2 },
          },
        }
      );
      const [guides, source] = editor.sections;
      const show = sinon.stub(this.owner.lookup("service:modal"), "show");
      editor.reviewUnindexedTopics(guides);
      const destination = show.firstCall.args[1].model.destinations.find(
        (option) => option.value === "10"
      );
      assert.strictEqual(destination.linkCount, MAX_LINKS_PER_SECTION - 1);
      const topics = [
        { id: 7, title: "Install" },
        { id: 8, title: "Configure" },
      ];
      const add = (selection) =>
        editor.addUnindexedTopics({ topics: selection, destination: "10" });
      assert.strictEqual(
        add(topics).error,
        i18n(`${PREFIX}.unindexed_topics.section_room`, {
          section: "Guides",
          count: 1,
        })
      );
      assert.deepEqual(add(topics.slice(0, 1)), { added: 1 });
      await settled();
      assert
        .dom(".doc-category-index-editor__capacity-message")
        .hasText(
          i18n(`${PREFIX}.link_limit`, { count: MAX_LINKS_PER_SECTION })
        );

      editor.selectedItems.add(source.items[0]);
      editor.batchReorderItems(null, guides, false);
      assert.strictEqual(source.items.length, 1);
      guides.items.pop();
      editor.batchReorderItems(null, guides, false);
      assert.strictEqual(source.items.length, 0);
      assert.strictEqual(guides.items.length, 2);
    });

    test("reports a validation error for an oversized restored draft", async function (assert) {
      const editor = await renderEditor([], {
        category: {
          doc_index_hidden_link_counts: { 10: MAX_LINKS_PER_SECTION - 1 },
        },
        transientData: {
          _docIndexEditorState: [
            {
              id: 10,
              title: "Guides",
              items: [
                { type: "manual", title: "One", href: "/one" },
                { type: "manual", title: "Two", href: "/two" },
              ],
            },
          ],
        },
      });
      assert.true(
        editor.validationErrors.includes(
          i18n(`${PREFIX}.link_limit`, { count: MAX_LINKS_PER_SECTION })
        )
      );
    });
  }
);
