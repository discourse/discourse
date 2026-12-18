import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

// The pasted email and its parsed result. Today's /admin/email/advanced-test
// keeps it on its controller, so it survives navigating away and back.
export default class EmailAdvancedTestState {
  /** @type {string | null} */
  @tracked email = null;

  /** @type {string | null} */
  @tracked text = null;

  /** @type {string | null} */
  @tracked elided = null;

  /** @type {1 | 2 | null} */
  @tracked format = null;

  @tracked loading = false;

  @action
  async run() {
    this.loading = true;
    try {
      const data = await ajax("/admin/email/advanced-test", {
        type: "POST",
        data: { email: this.email },
      });
      this.text = data.text;
      this.elided = data.elided;
      this.format = data.format;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }
}
