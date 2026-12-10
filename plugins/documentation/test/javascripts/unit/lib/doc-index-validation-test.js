import { module, test } from "qunit";
import { i18n } from "discourse-i18n";
import {
  MAX_LINKS_PER_SECTION,
  MAX_SECTIONS,
} from "discourse/plugins/documentation/discourse/lib/constants";
import validateDocIndexSections from "discourse/plugins/documentation/discourse/lib/doc-index-validation";

module("Unit | Lib | doc-index-validation", function () {
  test("accepts the exact section and link limits, and rejects overflow", function (assert) {
    const link = { title: "Link", href: "/a", type: "manual" };
    const sections = Array.from({ length: MAX_SECTIONS }, (_, index) => ({
      title: `Section ${index}`,
      links: [link],
    }));
    sections[0].links = Array.from(
      { length: MAX_LINKS_PER_SECTION },
      () => link
    );
    assert.deepEqual(validateDocIndexSections(sections), []);

    sections.push({ title: "Overflow", links: [link] });
    sections[0].links.push(link);
    sections[1].links = [...sections[0].links];
    assert.deepEqual(
      validateDocIndexSections(sections),
      [
        i18n(
          "documentation.category_settings.sidebar_structure_editor.section_limit",
          {
            count: MAX_SECTIONS,
          }
        ),
        i18n(
          "documentation.category_settings.sidebar_structure_editor.link_limit",
          {
            count: MAX_LINKS_PER_SECTION,
          }
        ),
      ],
      "reports both limits and deduplicates overflowing sections"
    );
  });

  test("allows the first section to have an empty title", function (assert) {
    const sections = [
      { title: "", links: [{ title: "Link", href: "/a", type: "manual" }] },
    ];

    const errors = validateDocIndexSections(sections);
    assert.deepEqual(errors, []);
  });

  test("returns error for non-first sections with empty title", function (assert) {
    const sections = [
      {
        title: "First",
        links: [{ title: "Link", href: "/a", type: "manual" }],
      },
      { title: "", links: [{ title: "Link", href: "/b", type: "manual" }] },
    ];

    const errors = validateDocIndexSections(sections);
    assert.strictEqual(errors.length, 1);
  });

  test("returns error for non-first sections with whitespace-only title", function (assert) {
    const sections = [
      {
        title: "First",
        links: [{ title: "Link", href: "/a", type: "manual" }],
      },
      { title: "   ", links: [{ title: "Link", href: "/b", type: "manual" }] },
    ];

    const errors = validateDocIndexSections(sections);
    assert.strictEqual(errors.length, 1);
  });

  test("does not return title error for first section even with multiple sections", function (assert) {
    const sections = [
      { title: "", links: [{ title: "Link", href: "/a", type: "manual" }] },
      {
        title: "Second",
        links: [{ title: "Link", href: "/b", type: "manual" }],
      },
    ];

    const errors = validateDocIndexSections(sections);
    assert.deepEqual(errors, []);
  });

  test("accepts named sections with no links", function (assert) {
    const sections = [{ title: "Empty", links: [] }];
    assert.deepEqual(validateDocIndexSections(sections), []);
  });

  test("allows an empty section already present in the saved index", function (assert) {
    const sections = [{ id: 42, title: "Topics", links: [] }];

    const errors = validateDocIndexSections(sections, new Set([42]));
    assert.deepEqual(errors, []);
  });

  test("returns error for links with empty title on non-topic type", function (assert) {
    const sections = [
      {
        title: "Section",
        links: [{ title: "", href: "/a", type: "manual" }],
      },
    ];

    const errors = validateDocIndexSections(sections);
    assert.strictEqual(errors.length, 1);
  });

  test("does not return link title error for topic type links", function (assert) {
    const sections = [
      {
        title: "Section",
        links: [{ title: "", href: "/a", type: "topic" }],
      },
    ];

    const errors = validateDocIndexSections(sections);
    assert.deepEqual(errors, []);
  });

  test("returns error for links with empty href", function (assert) {
    const sections = [
      {
        title: "Section",
        links: [{ title: "Link", href: "", type: "manual" }],
      },
    ];

    const errors = validateDocIndexSections(sections);
    assert.strictEqual(errors.length, 1);
  });

  test("returns error for links with whitespace-only href", function (assert) {
    const sections = [
      {
        title: "Section",
        links: [{ title: "Link", href: "   ", type: "manual" }],
      },
    ];

    const errors = validateDocIndexSections(sections);
    assert.strictEqual(errors.length, 1);
  });

  test("deduplicates identical errors across multiple sections", function (assert) {
    const sections = [
      { title: "First", links: [{ title: "A", href: "" }] },
      { title: "Second", links: [{ title: "B", href: "" }] },
    ];

    const errors = validateDocIndexSections(sections);
    assert.strictEqual(errors.length, 1);
  });
});
