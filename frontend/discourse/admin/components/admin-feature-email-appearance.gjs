import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminEmailStyleForm from "discourse/admin/components/admin-email-style-form";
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

// Spike: Email › Appearance is today's email style editor, HTML and CSS as
// sub-views (`field` in the tab's URL; HTML stays out). Leaving the tab with
// unsaved changes asks first, like today's page.
export default class AdminFeatureEmailAppearance extends Component {
  @service dialog;
  @service router;
  @service store;

  @tracked styles = null;

  #discarding = false;

  constructor() {
    super(...arguments);
    this.router.on("routeWillChange", this, this.guardUnsavedChanges);
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.router.off("routeWillChange", this, this.guardUnsavedChanges);
  }

  get fieldName() {
    return FIELDS.includes(this.args.queryParams?.field)
      ? this.args.queryParams.field
      : "html";
  }

  get fields() {
    return FIELDS.map((value) => ({
      value,
      label: i18n(`admin.customize.email_style.${value}`),
    }));
  }

  async load() {
    try {
      this.styles = await this.store.find("email-style");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  guardUnsavedChanges(transition) {
    if (
      !this.styles?.changed ||
      this.#discarding ||
      transition.isAborted ||
      sameTab(transition)
    ) {
      return;
    }
    transition.abort();
    this.dialog.confirm({
      message: i18n("admin.customize.theme.unsaved_changes_alert"),
      confirmButtonLabel: "admin.customize.theme.discard",
      cancelButtonLabel: "admin.customize.theme.stay",
      didConfirm: () => {
        this.#discarding = true;
        transition.retry();
      },
    });
  }

  @action
  selectField(field) {
    this.args.onChangeQueryParams({ field: field === "html" ? null : field });
  }

  <template>
    <DConditionalLoadingSpinner @condition={{eq this.styles null}}>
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
