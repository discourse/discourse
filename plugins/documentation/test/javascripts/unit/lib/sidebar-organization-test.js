import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  MAX_LINKS_PER_SECTION,
  MAX_SECTIONS,
} from "discourse/plugins/documentation/discourse/lib/constants";
import {
  bulkAddProposal,
  NEW_SECTION,
} from "discourse/plugins/documentation/discourse/lib/sidebar-organization";

module("Unit | Lib | sidebar-organization", function (hooks) {
  setupTest(hooks);

  test("previews every page of missing topics and splits full sections", async function (assert) {
    const pages = [];
    pretender.post("/doc-categories/indexes/1/unindexed_topics", (req) => {
      const { page } = JSON.parse(req.requestBody);
      pages.push(page);
      const topics = Array.from({ length: page === 4 ? 1 : 50 }, (_, i) => ({
        id: page * 50 + i + 1,
        title: `T${i}`,
      }));
      return response({ topics, total_count: 201, per_page: 50 });
    });
    const [destination] = await bulkAddProposal(
      {
        args: { categoryId: 1 },
        sections: [],
        allSections: [],
        unindexedDestinations: [{ value: NEW_SECTION }],
      },
      () => false
    );
    assert.deepEqual(pages, [0, 1, 2, 3, 4]);
    assert.deepEqual(
      destination.groups.map((group) => group.topics.length),
      [200, 1]
    );
    assert.notStrictEqual(
      destination.groups[0].label,
      destination.groups[1].label
    );
  });

  test("offers sections with room for the whole batch when the sidebar is at its section limit", async function (assert) {
    const topics = [{ id: 7 }, { id: 8 }];
    pretender.post("/doc-categories/indexes/1/unindexed_topics", () =>
      response({ topics, total_count: topics.length, per_page: 50 })
    );
    const sections = Array.from({ length: MAX_SECTIONS }, (_, i) => ({
      title: `Section ${i}`,
      items: [],
    }));
    const destinations = sections.map(({ title }, i) => ({
      value: String(i),
      path: title,
      linkCount:
        i === 0 ? MAX_LINKS_PER_SECTION - 2 : MAX_LINKS_PER_SECTION - 1,
    }));
    const options = await bulkAddProposal(
      {
        args: { categoryId: 1 },
        sections,
        allSections: sections,
        unindexedDestinations: destinations,
      },
      () => false
    );
    assert.deepEqual(
      options.map((option) => option.value),
      ["0"],
      "only the section with enough space is offered"
    );
    assert.deepEqual(
      options[0].groups[0].topics,
      topics,
      "the preview includes both topics"
    );
  });
});
