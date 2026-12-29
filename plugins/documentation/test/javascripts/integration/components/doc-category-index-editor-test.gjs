import {
  blur,
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import DMenus from "discourse/float-kit/components/d-menus";
import getURL, { setPrefix } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import DocCategoryIndexEditor from "discourse/plugins/documentation/discourse/components/doc-category-index-editor";

function indexData() {
  return [
    {
      text: "Getting started",
      links: [
        { text: "Install", href: "/t/install/1" },
        { text: "Configure", href: "/t/configure/2" },
      ],
    },
    {
      text: "Reference",
      links: [{ text: "API", href: "/t/api/3" }],
    },
  ];
}

async function renderEditor(data = indexData(), form, category) {
  let editor;
  const capture = (instance) => (editor = instance);

  await render(
    <template>
      <DMenus />
      <DocCategoryIndexEditor
        @category={{category}}
        @categoryId={{1}}
        @form={{form}}
        @indexData={{data}}
        @onRegisterEditor={{capture}}
      />
    </template>
  );

  return editor;
}

function allLinks(editor) {
  return editor.sections.flatMap((section) => section.items);
}

function stubUnindexedTopics(count = 0, topics = []) {
  const requests = [];
  pretender.post(getURL("/documentation/indexes/1/unindexed_topics"), (request) => {
    requests.push(JSON.parse(request.requestBody));
    return response({
      topics,
      total_count: count,
      page: 0,
      per_page: 50,
    });
  });
  return requests;
}

module(
  "Integration | Component | doc-category-index-editor | batch mode",
  function (hooks) {
    setupRenderingTest(hooks);
    hooks.beforeEach(() => stubUnindexedTopics());

    test("removes empty subsections and sections without confirmation", async function (assert) {
      const editor = await renderEditor([
        {
          text: "Guides",
          items: [{ type: "section", text: "Setup", links: [] }],
        },
      ]);
      const confirm = sinon.stub(
        this.owner.lookup("service:dialog"),
        "deleteConfirm"
      );

      await click('button[aria-label="Remove Setup"]');
      assert
        .dom('button[aria-label="Remove Setup"]')
        .doesNotExist("the empty subsection is removed");
      await click('button[aria-label="Remove Guides"]');

      assert.false(confirm.called, "neither empty section prompts");
      assert.true(
        editor.hasPendingChanges,
        "the removals are staged in the draft"
      );
      assert
        .dom(".empty-state__body")
        .hasText(
          i18n(
            "documentation.category_settings.sidebar_structure_editor.empty"
          )
        );
    });

    test("requesting removal of a populated section keeps the draft intact", async function (assert) {
      const editor = await renderEditor();
      const confirm = sinon.stub(
        this.owner.lookup("service:dialog"),
        "deleteConfirm"
      );

      await click('button[aria-label="Remove Getting started"]');

      assert.strictEqual(confirm.callCount, 1);
      assert.strictEqual(editor.sections.length, 2);
    });

    test("names multiselect and disclosure controls and identifies the controlled body", async function (assert) {
      const editor = await renderEditor([
        {
          text: "Guides",
          items: [
            {
              type: "section",
              text: "Setup",
              links: [{ text: "Install", href: "/install" }],
            },
          ],
        },
      ]);
      editor.toggleBatchMode();
      await settled();
      for (const name of [
        "Select section Guides",
        "Select section Setup",
        "Select link Install",
      ]) {
        assert.dom(`input[type=checkbox][aria-label="${name}"]`).exists();
      }

      const button = find('button[aria-label="Collapse Setup"]');
      const body = document.getElementById(
        button.getAttribute("aria-controls")
      );
      assert.dom(body).hasClass("doc-category-index-editor__section-body");
      assert.dom(button).hasAttribute("aria-expanded", "true");
      await click(button);
      assert.dom(button).hasAttribute("aria-label", "Expand Setup");
      assert.dom(button).hasAttribute("aria-expanded", "false");
      assert.dom(body).hasAttribute("aria-hidden", "true");
    });

    test("names a subsection destination with its parent when moving a selection", async function (assert) {
      const editor = await renderEditor([
        {
          text: "Guides",
          items: [
            {
              type: "section",
              text: "Setup",
              links: [
                { text: "Install", href: "/install" },
                { text: "Configure", href: "/configure" },
              ],
            },
          ],
        },
        { text: "Spare", links: [] },
      ]);
      const show = sinon.stub(this.owner.lookup("service:modal"), "show");
      editor.toggleBatchMode();
      await settled();
      await click('input[type=checkbox][aria-label="Select link Install"]');
      editor.moveSelection();

      const labels = show.lastCall.args[1].model.destinations.map(
        (destination) => destination.label
      );
      assert.true(
        labels.includes("Guides / Setup"),
        `the subsection is named with its parent (got ${labels.join(", ")})`
      );
      assert.false(labels.includes("Setup"), "not by its own name alone");
      assert.true(labels.includes("Spare"), "a top-level section keeps its name");
    });

    test("keeps automatic sections at the root and still accepts link moves into them", async function (assert) {
      const data = indexData();
      data[0].id = 21;
      const editor = await renderEditor(data, undefined, {
        doc_index_auto_section_id: 21,
      });
      const [automatic, manual] = editor.sections;
      const [autoId, manualId] = findAll("[data-doc-index-section]").map(
        (element) => element.dataset.docIndexSection
      );
      assert.false(editor.canAddChild(automatic));
      assert.true(editor.canAddChild(manual));
      assert.false(editor.canMoveTo(automatic, manualId));
      assert.false(editor.canMoveTo(manual, autoId));
      assert.true(editor.canMoveTo(manual.items[0], autoId));
      editor.toggleBatchMode();
      editor.toggleSectionSelection(automatic);
      assert.false(editor.canNestSelectedSections(manual));
      editor.batchMoveSectionsInside(manual);
      assert.deepEqual(editor.sections, [automatic, manual]);
    });

    test("it starts closed with nothing selected", async function (assert) {
      const editor = await renderEditor();

      assert.false(editor.batchMode, "batch mode is off");
      assert.strictEqual(editor.selectionCount, 0, "nothing is selected");
      assert.false(editor.hasSelection, "and it reports no selection");
    });

    test("closing with nothing selected needs no confirmation", async function (assert) {
      const editor = await renderEditor();
      const dialog = this.owner.lookup("service:dialog");
      const confirm = sinon.stub(dialog, "yesNoConfirm");

      editor.toggleBatchMode();
      await settled();
      editor.toggleBatchMode();
      await settled();

      assert.false(editor.batchMode, "it closes straight away");
      assert.false(confirm.called, "with nothing to lose, it does not ask");
    });

    test("confirming the close drops the selection", async function (assert) {
      const editor = await renderEditor();
      const dialog = this.owner.lookup("service:dialog");
      sinon
        .stub(dialog, "yesNoConfirm")
        .callsFake(({ didConfirm }) => didConfirm());

      editor.toggleBatchMode();
      await settled();
      editor.selectAll();
      await settled();
      editor.toggleBatchMode();
      await settled();

      assert.false(editor.batchMode, "batch mode is off");
      assert.strictEqual(
        editor.selectionCount,
        0,
        "and the selection does not survive it"
      );
    });

    test("it stays shut for a single section with one link", async function (assert) {
      const editor = await renderEditor([
        { text: "Only", links: [{ text: "Alone", href: "/t/alone/1" }] },
      ]);

      assert.false(
        editor.canToggleBatchMode,
        "there is nothing a batch could do that a single row control cannot"
      );
    });

    test("it refuses to open while a row is being edited", async function (assert) {
      const editor = await renderEditor();

      editor.sections[0].items[0].isEditing = true;
      await settled();

      assert.false(
        editor.canToggleBatchMode,
        "an open edit blocks batch mode, so a half-typed row cannot be bulk deleted"
      );
    });

    test("it refuses to open with no sections", async function (assert) {
      const editor = await renderEditor([]);

      assert.false(editor.canToggleBatchMode, "there is nothing to select");
    });

    test("selectAll takes every link when no section is selected", async function (assert) {
      const editor = await renderEditor();

      editor.toggleBatchMode();
      await settled();
      editor.selectAll();
      await settled();

      assert.strictEqual(
        editor.selectedItems.size,
        3,
        "all three links across both sections"
      );
      assert.strictEqual(
        editor.selectedSections.size,
        0,
        "and no sections, because none was selected first"
      );
    });

    test("selectAll takes every section once one section is selected", async function (assert) {
      const editor = await renderEditor();

      editor.toggleBatchMode();
      await settled();
      editor.selectedSections.add(editor.sections[0]);
      editor.selectAll();
      await settled();

      assert.strictEqual(
        editor.selectedSections.size,
        2,
        "selecting a section switches selectAll to operating on sections"
      );
      assert.strictEqual(
        editor.selectedItems.size,
        0,
        "and it leaves links alone"
      );
    });

    test("invert selection appears once in the batch toolbar and flips links across sections", async function (assert) {
      const editor = await renderEditor();
      const links = allLinks(editor);

      editor.toggleBatchMode();
      await settled();
      editor.selectedItems.add(links[0]);
      const label = i18n(
        "documentation.category_settings.sidebar_structure_editor.batch_invert"
      );
      const invert = `button[title="${label}"]`;
      assert.dom(invert).exists({ count: 1 });
      await click(`.doc-category-index-editor__batch-bar ${invert}`);

      assert.false(
        editor.selectedItems.has(links[0]),
        "the selected link is dropped"
      );
      assert.true(editor.selectedItems.has(links[1]), "and the rest are taken");
      assert.true(editor.selectedItems.has(links[2]));
    });

    test("invertSelection flips sections when a section is selected", async function (assert) {
      const editor = await renderEditor();

      editor.toggleBatchMode();
      await settled();
      editor.selectedSections.add(editor.sections[0]);
      editor.invertSelection();
      await settled();

      assert.false(
        editor.selectedSections.has(editor.sections[0]),
        "the selected section is dropped"
      );
      assert.true(
        editor.selectedSections.has(editor.sections[1]),
        "and the other is taken"
      );
    });

    test("clearSelection empties both sets", async function (assert) {
      const editor = await renderEditor();

      editor.toggleBatchMode();
      await settled();
      editor.selectedItems.add(allLinks(editor)[0]);
      editor.selectedSections.add(editor.sections[0]);
      editor.clearSelection();
      await settled();

      assert.strictEqual(editor.selectionCount, 0, "nothing is left selected");
    });

    test("a selection spanning links and sections reports as mixed", async function (assert) {
      const editor = await renderEditor();

      editor.toggleBatchMode();
      await settled();
      editor.selectedItems.add(allLinks(editor)[0]);
      await settled();

      assert.false(editor.isMixedSelection, "links alone are not mixed");

      editor.selectedSections.add(editor.sections[0]);
      await settled();

      assert.true(
        editor.isMixedSelection,
        "links and sections together are mixed, which is what blocks a drag"
      );
      assert.strictEqual(editor.selectionCount, 2, "and both are counted");
    });

    test("bulkDelete asks before removing anything", async function (assert) {
      const editor = await renderEditor();
      const dialog = this.owner.lookup("service:dialog");
      const confirm = sinon.stub(dialog, "yesNoConfirm");

      editor.toggleBatchMode();
      await settled();
      editor.selectedItems.add(allLinks(editor)[0]);
      editor.bulkDelete();
      await settled();

      assert.true(confirm.calledOnce, "it confirms first");
      assert.strictEqual(
        allLinks(editor).length,
        3,
        "and removes nothing until the reader agrees"
      );
    });

    test("bulkDelete removes only the selected links", async function (assert) {
      const editor = await renderEditor();
      const dialog = this.owner.lookup("service:dialog");
      sinon
        .stub(dialog, "yesNoConfirm")
        .callsFake(({ didConfirm }) => didConfirm());

      editor.toggleBatchMode();
      await settled();
      editor.selectedItems.add(editor.sections[0].items[0]);
      editor.bulkDelete();
      await settled();

      assert.deepEqual(
        allLinks(editor).map((link) => link.title),
        ["Configure", "API"],
        "the selected link goes and the others keep their order across sections"
      );
      assert.strictEqual(
        editor.sections.length,
        2,
        "and no section is removed"
      );
    });

    test("bulkDelete removes a selected section with its links", async function (assert) {
      const editor = await renderEditor();
      const dialog = this.owner.lookup("service:dialog");
      sinon
        .stub(dialog, "yesNoConfirm")
        .callsFake(({ didConfirm }) => didConfirm());

      editor.toggleBatchMode();
      await settled();
      editor.selectedSections.add(editor.sections[0]);
      editor.bulkDelete();
      await settled();

      assert.deepEqual(
        editor.sections.map((section) => section.title),
        ["Reference"],
        "the selected section goes"
      );
      assert.deepEqual(
        allLinks(editor).map((link) => link.title),
        ["API"],
        "and takes its links with it"
      );
    });

    test("bulkDelete empties the selection once it has run", async function (assert) {
      const editor = await renderEditor();
      const dialog = this.owner.lookup("service:dialog");
      sinon
        .stub(dialog, "yesNoConfirm")
        .callsFake(({ didConfirm }) => didConfirm());

      editor.toggleBatchMode();
      await settled();
      editor.selectedItems.add(allLinks(editor)[0]);
      editor.bulkDelete();
      await settled();

      assert.strictEqual(
        editor.selectionCount,
        0,
        "so the next delete cannot act on rows that are already gone"
      );
    });
  }
);

module(
  "Integration | Component | doc-category-index-editor | topic titles",
  function (hooks) {
    setupRenderingTest(hooks);
    hooks.beforeEach(() => stubUnindexedTopics());

    test("only a topic with a custom sidebar title gets a badge", async function (assert) {
      const topicTitle = "Installing Discourse";
      const prefix = ".doc-category-index-editor__";
      await renderEditor([
        {
          text: "Guides",
          links: [
            {
              text: topicTitle,
              topic_title: topicTitle,
              topic_id: 1,
              href: "/t/1",
            },
            { text: "Reference", href: "/reference" },
            {
              text: "Setup",
              topic_title: "Setup guide",
              topic_id: 2,
              href: "/t/2",
              custom_title: true,
            },
          ],
        },
      ]);

      assert.dom(prefix + "item-badge").exists({ count: 1 });
      assert.dom(prefix + "item-badge").hasAttribute("title", "Setup guide");

      const row = prefix + "link:first-child ";
      await click(row + prefix + "link-label");
      await fillIn(row + prefix + "link-title", "Install");
      await blur(row + prefix + "link-title");
      assert.dom(row + prefix + "link-title").exists();
      await click(prefix + "section-title");
      assert
        .dom(row + prefix + "item-badge")
        .hasText(
          i18n(
            "documentation.category_settings.sidebar_structure_editor.custom_title"
          )
        );

      await click(row + prefix + "link-label");
      await fillIn(row + prefix + "link-title", " " + topicTitle + " ");
      await blur(row + prefix + "link-title");
      assert.dom(row + prefix + "link-title").exists();
      await click(prefix + "section-title");
      assert.dom(row + prefix + "link-label").hasText(topicTitle);
      assert.dom(row + prefix + "item-badge").doesNotExist();
    });
  }
);

module(
  "Integration | Component | doc-category-index-editor | validation",
  function (hooks) {
    setupRenderingTest(hooks);
    hooks.beforeEach(() => stubUnindexedTopics());

    test("it finds links sharing an href across sections", async function (assert) {
      const editor = await renderEditor([
        { text: "One", links: [{ text: "A", href: "/t/same/1" }] },
        { text: "Two", links: [{ text: "B", href: "/t/same/1" }] },
      ]);

      assert.deepEqual(
        [...editor.duplicateHrefs],
        ["/t/same/1"],
        "a duplicate counts across sections, not only within one"
      );
    });

    test("it ignores links with no href", async function (assert) {
      const editor = await renderEditor([
        {
          text: "One",
          links: [
            { text: "A", href: "" },
            { text: "B", href: "" },
          ],
        },
      ]);

      assert.strictEqual(
        editor.duplicateHrefs.size,
        0,
        "two unfinished rows are not duplicates of each other"
      );
    });

    test("the forum prefix only affects duplicate detection for topic URLs", async function (assert) {
      setPrefix("/forum");
      pretender.get("/forum/session/csrf", () =>
        response({ csrf: "test-csrf-token" })
      );
      stubUnindexedTopics();

      const editor = await renderEditor([
        {
          text: "One",
          links: [
            { text: "A", href: "/t/same/1" },
            { text: "External dashboard", href: "/t/tools/dashboard" },
          ],
        },
        {
          text: "Two",
          links: [
            { text: "B", href: "/forum/t/same/1" },
            { text: "Forum dashboard", href: "/forum/t/tools/dashboard" },
          ],
        },
      ]);

      assert.deepEqual(
        [...editor.duplicateHrefs],
        ["/forum/t/same/1"],
        "only the topic links share a destination"
      );
      assert
        .dom(".doc-category-index-editor__duplicate-icon")
        .exists({ count: 2 }, "both topic links display a warning");
    });

    test("duplicate section titles are matched case insensitively", async function (assert) {
      const editor = await renderEditor([
        { text: "Reference", links: [{ text: "A", href: "/a" }] },
        { text: "reference", links: [{ text: "B", href: "/b" }] },
      ]);

      assert.deepEqual(
        [...editor.duplicateTitles],
        ["reference"],
        "casing does not make two sections distinct to a reader"
      );
    });

    test("duplicate hrefs are matched exactly", async function (assert) {
      const editor = await renderEditor([
        { text: "One", links: [{ text: "A", href: "/t/Same/1" }] },
        { text: "Two", links: [{ text: "B", href: "/t/same/1" }] },
      ]);

      assert.strictEqual(
        editor.duplicateHrefs.size,
        0,
        "unlike titles, a URL that differs in case is a different URL"
      );
    });

    test("the duplicate warning appears immediately before the custom title badge in each editing mode", async function (assert) {
      const setupTopic = {
        topic_id: 1,
        topic_title: "Setup guide",
        href: "/t/setup/1",
      };
      const editor = await renderEditor([
        {
          text: "Guides",
          links: [
            { ...setupTopic, text: "Quick start", custom_title: true },
            { ...setupTopic, text: setupTopic.topic_title },
          ],
        },
      ]);
      const prefix = ".doc-category-index-editor__";
      const row = prefix + "link:first-child ";
      const badge = row + prefix + "item-badge";
      const warning = row + prefix + "duplicate-icon";
      const assertAdjacent = () => {
        assert.dom(badge).hasStyle({ "font-weight": "400" });
        const badgeRect = findAll(badge)[0].getBoundingClientRect();
        const warningRect = findAll(warning)[0].getBoundingClientRect();
        const gap = badgeRect.left - warningRect.right;
        assert.true(gap >= 0, "the warning precedes the badge");
        assert.true(gap <= 8, "the warning is next to the badge");
        assert.true(
          Math.abs(
            warningRect.top +
              warningRect.bottom -
              (badgeRect.top + badgeRect.bottom)
          ) < 2,
          "their centers align"
        );
      };

      assert.dom(prefix + "item-badge").exists({ count: 1 });
      assert.dom(prefix + "duplicate-icon").exists({ count: 2 });
      assertAdjacent();
      await click(badge);
      assert.dom(row + prefix + "link-title").isFocused();
      assertAdjacent();
      await click(prefix + "section-title");
      editor.toggleBatchMode();
      await settled();
      assertAdjacent();
    });

    test("an expanded link validates its draft values", async function (assert) {
      const editor = await renderEditor();
      const row = ".doc-category-index-editor__link:first-child ";
      await click(row + ".doc-category-index-editor__link-label");

      assert.deepEqual(editor.validationErrors, []);
      await fillIn(row + ".doc-category-index-editor__link-url", "");
      assert.deepEqual(editor.validationErrors, [
        i18n(
          "documentation.category_settings.sidebar_structure_editor.validation_empty_link_url"
        ),
      ]);
      await fillIn(row + ".doc-category-index-editor__link-url", "/new");
      assert.deepEqual(editor.validationErrors, []);
    });

    test("leaving an incomplete link collapses it and preserves its validation error", async function (assert) {
      const editor = await renderEditor();
      const row = ".doc-category-index-editor__link:first-child ";
      const title = row + ".doc-category-index-editor__link-title";
      const url = row + ".doc-category-index-editor__link-url";
      await click(row + ".doc-category-index-editor__link-label");
      await fillIn(url, "");
      await click(".doc-category-index-editor__section-title");

      assert.dom(title).doesNotExist();
      assert
        .dom(row + ".doc-category-index-editor__edit-link")
        .hasAttribute("aria-invalid", "true");
      assert.strictEqual(editor.validationErrors.length, 1);
      await click(row + ".doc-category-index-editor__link-label");
      assert.dom(url).hasValue("");
      assert
        .dom(row + ".doc-category-index-editor__validation-error")
        .hasText(editor.validationErrors[0]);
    });

    test("removing a link inline focuses the next remove button", async function (assert) {
      const editor = await renderEditor();
      const removeButton = (label) =>
        `button[aria-label="${i18n("reorder.remove", { label })}"]`;

      await click(removeButton("Install"));

      assert.dom(removeButton("Install")).doesNotExist();
      assert.dom(removeButton("Configure")).isFocused();
      assert.true(editor.hasPendingChanges);
    });

    test("required titles are editable and blank titles are marked in place", async function (assert) {
      const form = { set: sinon.spy() };
      const editor = await renderEditor(
        [
          { text: "", links: [{ text: "A", href: "/a" }] },
          { text: "", links: [{ text: "B", href: "/b" }] },
        ],
        form
      );
      const title = ".doc-category-index-editor__section-title";
      assert.dom(title).exists({ count: 2 });
      assert.dom(title + '[aria-invalid="true"]').exists({ count: 1 });

      await fillIn(title + '[aria-invalid="true"]', "Resources");
      assert.dom(title + '[aria-invalid="true"]').doesNotExist();
      assert.deepEqual(editor.validationErrors, []);
      assert.strictEqual(
        JSON.parse(form.set.withArgs("doc_index_sections").lastCall.args[1])
          .sections[1].title,
        "Resources"
      );
    });

    test("the first section stays untitled without complaint", async function (assert) {
      const editor = await renderEditor([
        { text: "", links: [{ text: "A", href: "/a" }] },
      ]);

      assert.dom(".doc-category-index-editor__section-title").hasValue("");
      assert.dom(".doc-category-index-editor__validation-error").doesNotExist();
      assert.deepEqual(
        editor.validationErrors,
        [],
        "so nothing blocks the save"
      );
    });
  }
);

const UNINDEXED =
  "documentation.category_settings.sidebar_structure_editor.unindexed_topics";

function topicIndexData() {
  return [
    {
      id: 10,
      text: "Start here",
      links: [{ text: "Install", href: "/t/install/1", topic_id: 1 }],
    },
    {
      id: 11,
      text: "Reference",
      links: [
        { text: "External", href: "https://example.com/reference" },
        { text: "Guide", href: "/t/guide/5" },
      ],
    },
  ];
}

async function renderTopicEditor(data = topicIndexData()) {
  let editor;
  const capture = (instance) => (editor = instance);

  await render(
    <template>
      <ModalContainer />
      <DocCategoryIndexEditor
        @categoryId={{1}}
        @indexData={{data}}
        @onRegisterEditor={{capture}}
      />
    </template>
  );

  return editor;
}

function topic(id) {
  return { id, title: `Topic ${id}`, slug: `topic-${id}`, category_id: 1 };
}

module(
  "Integration | Component | doc-category-index-editor | unindexed topics",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.toasts = this.owner.lookup("service:toasts");
    });

    test("counts this category's topics that the draft leaves out", async function (assert) {
      const requests = stubUnindexedTopics(3);
      await renderTopicEditor();

      assert.deepEqual(
        requests,
        [
          {
            exclude_topic_ids: [1],
            exclude_hrefs: ["/t/guide/5"],
            include_subcategories: false,
            page: 0,
            limit: 0,
          },
        ],
        "it asks once for a count, sending links without a topic id as hrefs"
      );
      assert
        .dom(".doc-category-index-editor__missing-topics")
        .includesText(i18n(`${UNINDEXED}.count`, { count: 3 }));
    });

    test("reserves the notice space when every topic is in the index", async function (assert) {
      stubUnindexedTopics(0);
      await renderTopicEditor();

      assert
        .dom(".doc-category-index-editor__missing-topics")
        .hasAttribute("inert", "", "the reserved notice offers no actions");
    });

    test("the section Add menu follows the draft's missing topics", async function (assert) {
      pretender.post(
        "/documentation/indexes/1/unindexed_topics",
        (request) => {
          const { exclude_topic_ids } = JSON.parse(request.requestBody);
          return response({
            total_count: exclude_topic_ids.includes(7) ? 0 : 1,
          });
        }
      );
      const editor = await renderEditor(topicIndexData());
      const menu = ".section-add-menu-trigger";
      const review = ".doc-category-index-editor__review-section-topics";
      await click(menu);
      assert.dom(review).exists("the missing topic can be added");
      await click(menu);

      editor.addUnindexedTopics({ topics: [topic(7)], destination: "11" });
      await settled();
      await click(menu);
      assert
        .dom(".doc-category-index-editor__add-topic")
        .exists("the menu is open");
      assert
        .dom(review)
        .doesNotExist("another section now contains the last missing topic");
      assert
        .dom(".section-add-menu-content hr")
        .doesNotExist("the divider is hidden too");
      await click(menu);

      await click('button[aria-label="Remove Topic 7"]');
      await click(menu);
      assert
        .dom(review)
        .exists("removing the link makes the topic available again");
    });

    test("recounts only when the draft's topics change", async function (assert) {
      const requests = stubUnindexedTopics(3);
      const editor = await renderTopicEditor();

      editor.applyItemMove({
        item: editor.sections[1],
        fromList: "doc-index-root",
        toList: "doc-index-root",
        proposedFromItems: [editor.sections[1], editor.sections[0]],
        proposedToItems: [editor.sections[1], editor.sections[0]],
      });
      editor.sections[0].title = "Renamed";
      editor._saveToTransientData();
      await settled();

      assert.strictEqual(
        requests.length,
        1,
        "reordering and retitling point at the same topics"
      );

      editor.sections[0].items.splice(1, 1);
      editor._saveToTransientData();
      await settled();

      assert.strictEqual(requests.length, 2, "removing a link does not");
      assert.deepEqual(
        requests[1].exclude_hrefs,
        [],
        "neither the removed topic nor the external link is excluded"
      );
    });

    test("Add to section indents only the open menu and distinguishes same-named destinations", async function (assert) {
      stubUnindexedTopics(1, [topic(8)]);
      const basics = { type: "section", text: "Basics", links: [] };
      await renderTopicEditor([
        { id: 1, text: "Start / here", items: [{ ...basics, id: 2 }] },
        {
          id: 3,
          text: "Guides",
          items: [
            {
              type: "section",
              id: 4,
              text: "Setup",
              items: [{ ...basics, id: 5 }],
            },
          ],
        },
      ]);
      await click(".doc-category-index-editor__review-topics");

      const trigger = find(
        ".doc-category-unindexed-topics .form-kit__control-menu-trigger"
      );
      assert.dom(trigger).hasText("Basics").hasAttribute("data-value", "5");
      const selectedLabel = trigger.querySelector(".d-button-label");
      const subsectionOffset = selectedLabel.offsetLeft;
      await click(trigger);

      const labels = findAll(
        ".doc-category-unindexed-topics__destination-label"
      );
      assert.deepEqual(
        labels.map((label) => label.textContent.trim()),
        [
          "Start / here",
          "Basics",
          "Guides",
          "Setup",
          "Basics",
          i18n(`${UNINDEXED}.new_section`, {
            title: i18n(
              "documentation.category_settings.sidebar_structure_editor.all_topics_section"
            ),
          }),
        ]
      );
      assert.deepEqual(
        labels.map((label) => label.style.getPropertyValue("--section-depth")),
        ["0", "1", "0", "1", "2", "0"]
      );
      assert
        .dom(labels[1].closest("button"))
        .hasAria("label", "Start / here / Basics");
      assert
        .dom(labels[4].closest("button"))
        .hasAria("label", "Guides / Setup / Basics")
        .hasAria("current", "true");
      await click(labels[0]);
      assert.dom(trigger).hasText("Start / here");
      assert.strictEqual(
        selectedLabel.offsetLeft,
        subsectionOffset,
        "a selected subsection starts at the same position as a selected root"
      );
      await formKit().field("section_id").select("2");
      assert
        .dom(".doc-category-unindexed-topics__destination-label")
        .doesNotExist();
      assert.dom(trigger).hasText("Basics").hasAttribute("data-value", "2");
      await formKit().field("topic_8").toggle();
      await click(".doc-category-unindexed-topics__add");
      assert
        .dom(
          '[aria-label="Start / here"] [aria-label="Basics"] .doc-category-index-editor__link-label'
        )
        .hasText("Topic 8");
    });

    test("Review topics preselects the last section", async function (assert) {
      stubUnindexedTopics(2);
      const modal = this.owner.lookup("service:modal");
      const show = sinon.stub(modal, "show");
      await renderTopicEditor();

      await click(".doc-category-index-editor__review-topics");

      const { model } = show.firstCall.args[1];
      assert.deepEqual(
        model.destinations.map((option) => option.value),
        ["10", "11", "new"],
        "existing sections and a new section are offered"
      );
      assert.strictEqual(model.initialDestination, "11");
      assert.deepEqual(
        model.getReferences(),
        {
          topicIds: [1],
          hrefs: ["/t/guide/5"],
        },
        "and the picker excludes what the whole draft points at"
      );
    });

    test("a section's own entry preselects that section", async function (assert) {
      stubUnindexedTopics(2);
      const modal = this.owner.lookup("service:modal");
      const show = sinon.stub(modal, "show");
      const editor = await renderTopicEditor();

      editor.reviewUnindexedTopics(editor.sections[0]);

      assert.strictEqual(show.firstCall.args[1].model.initialDestination, "10");
    });

    test("adding skips topics the draft already holds", async function (assert) {
      stubUnindexedTopics(2);
      const editor = await renderTopicEditor();

      const result = editor.addUnindexedTopics({
        topics: [topic(1), topic(5), topic(7)],
        destination: "10",
      });
      await settled();

      assert.deepEqual(result, { added: 1 }, "1 by id, 5 by its topic URL");
      assert.deepEqual(
        editor.sections[0].items.map((link) => link.href),
        ["/t/install/1", "/t/topic-7/7"],
        "the new link goes after the existing ones"
      );
      assert.strictEqual(
        this.toasts.activeToasts.at(-1).options.data.message,
        i18n(`${UNINDEXED}.added`, { count: 1, section: "Start here" })
      );
    });

    test("full destinations offer a new section with a unique title", async function (assert) {
      stubUnindexedTopics(2);
      const base = i18n(
        "documentation.category_settings.sidebar_structure_editor.all_topics_section"
      );
      const links = Array.from({ length: 200 }, (_, index) => ({
        text: `Link ${index}`,
        href: `/l/${index}`,
      }));
      const modal = this.owner.lookup("service:modal");
      const show = sinon.stub(modal, "show");
      const editor = await renderTopicEditor([{ id: 10, text: base, links }]);
      editor.reviewUnindexedTopics();
      const { model } = show.firstCall.args[1];

      assert.deepEqual(
        model.destinations.map((option) => option.value),
        ["10", "new"],
        "a full section is not a dead end"
      );
      const result = model.addTopics({
        topics: [topic(7)],
        destination: "new",
      });
      await settled();
      assert.strictEqual(
        result.added,
        1,
        "the new destination accepts the reviewed topic"
      );
      assert.strictEqual(
        editor.sections[1].title,
        i18n(`${UNINDEXED}.numbered_section`, { title: base, count: 2 }),
        "the editor does not create a duplicate section title"
      );
    });

    test("new-section capacity errors name the same unique title offered in the picker", async function (assert) {
      stubUnindexedTopics(2);
      const base = i18n(
        "documentation.category_settings.sidebar_structure_editor.all_topics_section"
      );
      const editor = await renderTopicEditor([
        { id: 10, text: base, links: [] },
      ]);
      const result = editor.addUnindexedTopics({
        topics: Array.from({ length: 201 }, (_, index) => topic(index + 1000)),
        destination: "new",
      });
      const title = i18n(`${UNINDEXED}.numbered_section`, {
        title: base,
        count: 2,
      });
      assert.strictEqual(
        result.error,
        i18n(`${UNINDEXED}.section_room`, { section: title, count: 200 }),
        "the error identifies the new, numbered section"
      );
      assert.strictEqual(
        editor.sections.length,
        1,
        "refusing the add creates no section"
      );
    });

    test("a new destination is hidden at the section limit", async function (assert) {
      stubUnindexedTopics(2);
      const data = Array.from({ length: 50 }, (_, index) => ({
        id: index + 1,
        text: `Section ${index}`,
        links: [],
      }));
      const modal = this.owner.lookup("service:modal");
      const show = sinon.stub(modal, "show");
      const editor = await renderTopicEditor(data);
      editor.reviewUnindexedTopics();
      assert.false(
        show.firstCall.args[1].model.destinations.some(
          (option) => option.value === "new"
        ),
        "the destination picker respects the server's section limit"
      );
    });

    test("refuses to overfill a section", async function (assert) {
      stubUnindexedTopics(2);
      const links = Array.from({ length: 199 }, (_, i) => ({
        text: `Link ${i}`,
        href: `/l/${i}`,
      }));
      const editor = await renderTopicEditor([{ id: 10, text: "Full", links }]);

      const result = editor.addUnindexedTopics({
        topics: [topic(7), topic(8)],
        destination: "10",
      });

      assert.strictEqual(
        result.error,
        i18n(`${UNINDEXED}.section_room`, { section: "Full", count: 1 })
      );
      assert.strictEqual(
        editor.sections[0].items.length,
        199,
        "nothing is added"
      );
    });
  }
);

module(
  "Integration | Component | doc-category-index-editor | nested sections",
  function (hooks) {
    setupRenderingTest(hooks);
    hooks.beforeEach(() => stubUnindexedTopics());

    test("adds titled subsections up to the three-level limit", async function (assert) {
      await renderEditor([{ text: "Guides", links: [] }]);
      const add = ".doc-category-index-editor__add-subsection";
      const title = "input.doc-category-index-editor__section-title:focus";

      const menu = ".section-add-menu-trigger";
      await click(menu);
      await click(add);
      assert.dom(title).isFocused();
      await fillIn(title, "Docs");
      await click(`[role="group"][aria-label="Docs"] ${menu}`);
      await click(add);
      await fillIn(title, "Sidebar");

      const sidebar = '[role="group"][aria-label="Sidebar"]';
      assert.dom(sidebar).exists("the third-level section is visible");
      await click(`${sidebar} ${menu}`);
      assert.dom(".section-add-menu-content").exists();
      assert.dom(add).doesNotExist("the deepest menu omits Subsection");
      assert
        .dom(sidebar)
        .doesNotIncludeText(
          i18n(
            "documentation.category_settings.sidebar_structure_editor.section_depth_limit",
            { count: 3 }
          ),
          "reaching the limit does not display a message"
        );
    });

    test("groups same-named destinations under their respective parents", async function (assert) {
      const child = () => ({ type: "section", text: "Setup", links: [] });
      await renderEditor([
        {
          text: "Guides / help",
          items: [
            { type: "link", text: "Overview", href: "/overview" },
            child(),
          ],
        },
        { text: "Reference", items: [child()] },
      ]);

      await click(".doc-category-index-editor__drag-handle");
      const tree = ".d-reorderable-list__destinations";
      const source = `${tree}[aria-label="Guides / help"]`;
      const target = `${tree}[aria-label="Reference"]`;
      assert
        .dom(".d-reorderable-list__destination-parent")
        .hasText("Guides / help", "the current section labels its children");
      assert
        .dom(`${source} [role="menuitem"]`)
        .hasText("Setup", "only the local title appears");
      assert
        .dom(`${target} [role="menuitem"]`)
        .hasText("Setup", "the other branch has its own Setup");
      await click(`${target} [role="menuitem"]`);
      assert
        .dom(
          '[aria-label="Reference"] [aria-label="Setup"] .doc-category-index-editor__link-label'
        )
        .hasText("Overview", "moves to the selected branch");
    });

    test("offers only parents that can receive the whole subsection", async function (assert) {
      await renderEditor([
        { text: "", links: [] },
        {
          text: "Guides",
          items: [
            {
              type: "section",
              text: "Install",
              items: [{ type: "section", text: "Linux", links: [] }],
            },
          ],
        },
        {
          text: "Reference",
          items: [{ type: "section", text: "API", links: [] }],
        },
      ]);

      const section = '[aria-label="Install"]';
      await click(
        `${section} > .doc-category-index-editor__section-header .doc-category-index-editor__move-section`
      );
      const destinations = findAll(".d-reorderable-list__move-item.--list");
      assert.deepEqual(
        destinations.map((button) => button.textContent.trim()),
        ["Top level", "Reference"],
        "excludes unnamed sections, the current parent, the subtree and parents that are too deep"
      );
      assert
        .dom(".d-reorderable-list__move-item.--down")
        .doesNotExist("a step into the subtree is unavailable too");
      await click(destinations[1]);
      assert
        .dom(`[aria-label="Reference"] ${section} [aria-label="Linux"]`)
        .exists("moves the whole subsection");
    });

    test("moves a subsection out and stages the resulting tree", async function (assert) {
      const form = { set: sinon.spy() };
      const editor = await renderEditor(
        [
          {
            text: "Guides",
            items: [
              { type: "link", text: "Pages", href: "/pages" },
              {
                type: "section",
                text: "Docs",
                items: [
                  { type: "link", text: "Create a doc", href: "/create" },
                  {
                    type: "section",
                    text: "Sidebar",
                    links: [{ text: "Sidebar items", href: "/sidebar" }],
                  },
                ],
              },
            ],
          },
        ],
        form
      );

      const header =
        '[aria-label="Sidebar"] > .doc-category-index-editor__section-header';
      assert
        .dom(`${header} .doc-category-index-editor__section-title-field button`)
        .hasAttribute(
          "aria-label",
          i18n("reorder.remove", { label: "Sidebar" })
        );
      await click(`${header} .doc-category-index-editor__move-section`);
      assert.dom('[role="menuitem"].--danger').doesNotExist();
      const parent = findAll(".d-reorderable-list__move-item.--list").find(
        (item) => item.textContent.trim() === "Guides"
      );
      await click(parent);
      assert.deepEqual(
        editor.sections[0].items.map((item) => item.title),
        ["Pages", "Docs", "Sidebar"]
      );

      const payload = JSON.parse(
        form.set.withArgs("doc_index_sections").lastCall.args[1]
      );
      const items = payload.sections[0].items;
      assert.deepEqual(
        items.map((item) => [item.type, item.title]),
        [
          ["link", "Pages"],
          ["section", "Docs"],
          ["section", "Sidebar"],
        ]
      );
      assert.strictEqual(items[2].links[0].title, "Sidebar items");
    });
  }
);
