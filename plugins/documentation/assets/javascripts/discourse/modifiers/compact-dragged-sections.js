import { modifier } from "ember-modifier";
import { viewportCap } from "discourse/lib/resize-measurements";
import { registerDragAndDropMonitor } from "discourse/ui-kit/modifiers/d-drag-and-drop-monitor";

const MAX_EXPANDED_DRAG_HEIGHT = 600;

function dragHeightLimit(toolbarHeight = 0) {
  return Math.min(
    MAX_EXPANDED_DRAG_HEIGHT,
    viewportCap("vertical") - toolbarHeight
  );
}

export default modifier((editor) => {
  let folded = [];

  function restore() {
    for (const section of folded) {
      delete section.dataset.docIndexDragFold;
    }
    folded = [];
  }

  function prepareTouch(event) {
    if (event.pointerType !== "touch" || !event.isPrimary) {
      return;
    }
    const section = event.target
      .closest(".doc-category-index-editor__move-section")
      ?.closest("[data-doc-index-section]");
    // A tap still opens the move menu. CSS waits for the list's touch drag.
    section?.toggleAttribute(
      "data-doc-index-tall",
      section.offsetHeight > dragHeightLimit()
    );
  }

  function fold(event) {
    const handle = event.target.closest?.(
      ".doc-category-index-editor__move-section, .doc-category-index-editor__batch-drag-handle"
    );
    if (event.defaultPrevented || !handle || !editor.contains(handle)) {
      return;
    }

    const bar = handle.closest(".doc-category-index-editor__batch-bar");
    const candidates = bar
      ? editor.querySelectorAll("[data-doc-index-section].--selected")
      : [handle.closest("[data-doc-index-section]")];
    const limit = dragHeightLimit(bar?.offsetHeight);
    folded = Array.from(candidates).filter(
      (section) => section.offsetHeight > limit
    );
    for (const section of folded) {
      section.dataset.docIndexDragFold = "";
    }
  }

  // Listen on window so the list can accept the drag on document before the browser captures its preview.
  window.addEventListener("dragstart", fold);
  editor.addEventListener("pointerdown", prepareTouch);
  const stopMonitor = registerDragAndDropMonitor(() => ({ onDrop: restore }));
  return () => {
    stopMonitor();
    window.removeEventListener("dragstart", fold);
    editor.removeEventListener("pointerdown", prepareTouch);
    restore();
  };
});
