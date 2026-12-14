import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "discourse/lib/service";
import Permalink from "discourse/admin/models/permalink";
import { removeValueFromArray } from "discourse/lib/array-tools";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import { clipboardCopy } from "discourse/lib/utilities";
import { i18n } from "discourse-i18n";
import DialogService from "discourse/dialog-holder/services/dialog";
import ToastsService from "discourse/float-kit/services/toasts";

export default class AdminPermalinksIndexController extends Controller {
  @service(() => DialogService) dialog;
  @service(() => ToastsService) toasts;

  @tracked loading = false;

  /** @type {string | null} */
  @tracked filter = null;
  @autoTrackedArray model;

  get showEmptyList() {
    return !this.loading && !this.filter && this.model.length === 0;
  }

  @action
  onFilterChange(event) {
    this.filter = event.target.value;
    discourseDebounce(this, this.#loadPermalinks, INPUT_DELAY);
  }

  @action
  onResetFilters() {
    this.filter = null;
    this.#loadPermalinks();
  }

  @action
  copyUrl(pl) {
    let linkElement = document.querySelector(`#admin-permalink-${pl.id}`);
    clipboardCopy(linkElement.textContent);
    this.toasts.success({
      duration: "short",
      data: {
        message: i18n("admin.permalink.copy_success"),
      },
    });
  }

  @action
  destroyRecord(permalink) {
    this.dialog.deleteConfirm({
      title: i18n("admin.permalink.delete_confirm"),
      didConfirm: async () => {
        try {
          await this.store.destroyRecord("permalink", permalink);
          removeValueFromArray(this.model, permalink);
        } catch {
          this.dialog.alert(i18n("generic_error"));
        }
      },
    });
  }

  async #loadPermalinks() {
    this.loading = true;

    try {
      this.model = await Permalink.findAll(this.filter);
    } finally {
      this.loading = false;
    }
  }
}
