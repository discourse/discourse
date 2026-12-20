import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminEmailStyleForm from "discourse/admin/components/admin-email-style-form";
import { confirmLeavingUnsavedEmailStyle } from "discourse/admin/lib/email-style-unsaved-changes";
import DSegmentedControl from "discourse/components/d-segmented-control";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

const FIELDS = ["html", "css"];

function sameTab(transition) {
  const { from, to } = transition;
  return (
    from?.name === to?.name &&
    JSON.stringify([from?.params, from?.parent?.params]) ===
      JSON.stringify([to?.params, to?.parent?.params])
  );
}

/**
 * Email › Appearance in its feature tab: today's email style editor, with
 * HTML and CSS as sub-views (`field` in the tab's query params; HTML, the
 * default, stays out). Leaving the tab with unsaved changes asks first, as
 * today's editor does; switching between HTML and CSS keeps the edits.
 */
export default class AdminFeatureEmailAppearance extends Component {
  @service dialog;
  @service router;
  @service store;

  @tracked styles = null;

  #discarding = false;

  constructor() {
    super(...arguments);
    this.router.on("routeWillChange", this, this.#guardUnsavedChanges);
    this.#load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.router.off("routeWillChange", this, this.#guardUnsavedChanges);
  }

  get fieldName() {
    const field = this.args.queryParams?.field;
    return FIELDS.includes(field) ? field : "html";
  }

  get fields() {
    return FIELDS.map((value) => ({
      value,
      label: i18n(`admin.customize.email_style.${value}`),
    }));
  }

  @action
  selectField(field) {
    this.args.onChangeQueryParams?.({ field: field === "html" ? null : field });
  }

  async #load() {
    try {
      const styles = await this.store.find("email-style");
      if (!this.isDestroying) {
        this.styles = styles;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  #guardUnsavedChanges(transition) {
    if (
      !this.styles?.changed ||
      this.#discarding ||
      transition.isAborted ||
      sameTab(transition)
    ) {
      return;
    }
    confirmLeavingUnsavedEmailStyle(this.dialog, transition, () => {
      this.#discarding = true;
    });
  }

  <template>
    <DConditionalLoadingSpinner @condition={{not this.styles}}>
      <DSegmentedControl
        class="admin-email-appearance__fields"
        @items={{this.fields}}
        @name="email-style-field"
        @onSelect={{this.selectField}}
        @value={{this.fieldName}}
      />
      <AdminEmailStyleForm
        @fieldName={{this.fieldName}}
        @styles={{this.styles}}
      />
    </DConditionalLoadingSpinner>
  </template>
}
