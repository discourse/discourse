import { i18n } from "discourse-i18n";
import {
  MAX_LINKS_PER_SECTION,
  MAX_SECTION_DEPTH,
  MAX_SECTIONS,
} from "./constants.js";
import {
  isIndexSection,
  sectionEntries,
  sectionLinkCount,
  sectionLinks,
} from "./doc-index-tree.js";

export default function validateDocIndexSections(sections, emptySectionIds) {
  const errors = new Set();

  const entries = [...sectionEntries(sections)];
  if (entries.length > MAX_SECTIONS) {
    errors.add(
      i18n(
        "documentation.category_settings.sidebar_structure_editor.section_limit",
        {
          count: MAX_SECTIONS,
        }
      )
    );
  }

  for (const { section, ancestors } of entries) {
    const links = sectionLinks(section);
    const hasChildren = section.items?.some(isIndexSection);
    if (ancestors.length >= MAX_SECTION_DEPTH) {
      errors.add(
        i18n(
          "documentation.category_settings.sidebar_structure_editor.section_depth_limit",
          {
            count: MAX_SECTION_DEPTH,
          }
        )
      );
    }
    if (sectionLinkCount(section) > MAX_LINKS_PER_SECTION) {
      errors.add(
        i18n(
          "documentation.category_settings.sidebar_structure_editor.link_limit",
          {
            count: MAX_LINKS_PER_SECTION,
          }
        )
      );
    }
    if ((section !== sections[0] || hasChildren) && !section.title?.trim()) {
      errors.add(
        i18n(
          "documentation.category_settings.sidebar_structure_editor.validation_empty_section_title"
        )
      );
    }
    if (
      !section.title?.trim() &&
      links.length === 0 &&
      !hasChildren &&
      !emptySectionIds?.has(section.id)
    ) {
      errors.add(
        i18n(
          "documentation.category_settings.sidebar_structure_editor.validation_empty_section"
        )
      );
    }
    for (const link of links) {
      if (!link.title?.trim() && link.type !== "topic") {
        errors.add(
          i18n(
            "documentation.category_settings.sidebar_structure_editor.validation_empty_link_title"
          )
        );
      }
      if (!link.href?.trim()) {
        errors.add(
          i18n(
            "documentation.category_settings.sidebar_structure_editor.validation_empty_link_url"
          )
        );
      }
    }
  }

  return [...errors];
}
