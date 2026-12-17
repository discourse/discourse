import { click } from "@ember/test-helpers";
import { query } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

class Notificationstracking {
  constructor(selector) {
    if (selector instanceof HTMLElement) {
      this.element = selector;
    } else {
      this.element = query(selector);
    }
  }

  async selectLevelId(levelId) {
    // TODO (select-kit-replacement-cleanup): Keep only the select after rollout.
    if (this.element.matches(".d-select")) {
      await dSelect(this.element).select(levelId);
      return;
    }
    await click(this.element);
    await click(this.content().querySelector(`[data-level-id="${levelId}"]`));
  }

  content() {
    const identifier = this.element.dataset.identifier;
    return document.querySelector(
      `[data-content][data-identifier="${identifier}"]`
    );
  }
}

export default function notificationsTracking(
  selector = ".notifications-tracking-trigger"
) {
  return new Notificationstracking(selector);
}
