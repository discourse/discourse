import { get } from "@ember/object";
import { i18n } from "discourse-i18n";
import { MAX_LINKS_PER_SECTION } from "./constants.js";
import { topicIdFromHref } from "./doc-index-unindexed-topics.js";

export function canPlaceTopic(model, currentUser, settings) {
  return (
    currentUser?.admin &&
    settings.documentation_enabled &&
    (model.creatingTopic ||
      (model.editingFirstPost &&
        model.topic?.visible &&
        !model.topic.is_shared_draft)) &&
    !model.unlistTopic &&
    get(model, "category.doc_sidebar_placement_enabled")
  );
}

export function placementChoice(model) {
  const choice = model.docSidebarChoice;
  if (
    !choice ||
    choice.categoryId !== model.categoryId ||
    choice.topicId !== (model.editingFirstPost ? model.topic.id : undefined)
  ) {
    return null;
  }
  if (choice.id === "new") {
    return choice.title?.trim() ? choice : null;
  }
  return choice.id == null || /^[1-9]\d*$/.test(choice.id) ? choice : null;
}

export function sectionOptions(sections, topicId, parents = []) {
  return (sections ?? []).flatMap((section) => {
    const sectionName =
      section.text ||
      i18n(
        "documentation.category_settings.sidebar_structure_editor.first_section_no_title"
      );
    const parent = parents.at(-1);
    const items = section.items ?? section.links ?? [];
    const current =
      !!topicId &&
      items.some(
        (item) =>
          item.type !== "section" &&
          (item.topic_id ?? topicIdFromHref(item.href)) === topicId
      );
    const option = {
      id: String(section.id),
      sectionName,
      label: parent ? `${parent.label} / ${sectionName}` : sectionName,
      parents,
      current,
    };
    const children =
      section.items?.filter((item) => item.type === "section") ?? [];
    const linkCount =
      section.links?.length ?? (section.items?.length ?? 0) - children.length;
    const options = sectionOptions(children, topicId, [...parents, option]);
    if (current || (!section.full && linkCount < MAX_LINKS_PER_SECTION)) {
      options.unshift(option);
    }
    return options;
  });
}

export async function preparePlacement(model, container) {
  model.setProperties({
    docSidebarSectionId: null,
    docSidebarNewSection: null,
    docSidebarEditPlacement: undefined,
  });
  if (
    !canPlaceTopic(
      model,
      container.lookup("service:current-user"),
      container.lookup("service:site-settings")
    )
  ) {
    return;
  }
  const choice = placementChoice(model);
  if (!choice) {
    return;
  }
  if (model.editingFirstPost) {
    model.set("docSidebarEditPlacement", {
      category_id: model.categoryId,
      from_section_id: choice.fromSectionId,
      section_id: choice.id === "new" ? null : choice.id,
      new_section: choice.id === "new" ? choice.title : null,
    });
    return;
  }
  if (choice.id === "new") {
    model.set("docSidebarNewSection", choice.title.trim());
  } else if (
    sectionOptions(model.category.doc_category_index).some(
      (section) => section.id === choice.id
    )
  ) {
    model.set("docSidebarSectionId", choice.id);
  } else {
    await container
      .lookup("service:dialog")
      .alert(i18n("documentation.placement.section_unavailable"));
  }
}
