import Component from "@glimmer/component";
import { action, get } from "@ember/object";
import { service } from "@ember/service";
import EmailStylesEditor from "discourse/admin/components/email-styles-editor";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Today's email style editor for one field (`@fieldName`: html or css) of
// `@styles`, with its save button.
export default class AdminEmailStyleForm extends Component {
  @service dialog;

  get saveButtonText() {
    return this.args.styles.isSaving
      ? i18n("saving")
      : i18n("admin.customize.save");
  }

  get saveDisabled() {
    // `changed` is a plain property, so read it with `get` to track it.
    return !get(this.args.styles, "changed") || this.args.styles.isSaving;
  }

  @action
  async save() {
    const styles = this.args.styles;
    if (styles.isSaving) {
      return;
    }
    try {
      await styles.update(styles.getProperties("html", "css"));
    } catch (e) {
      const errors = e.jqXHR?.responseJSON?.errors;
      this.dialog.alert(
        errors
          ? i18n("admin.customize.email_style.save_error_with_reason", {
              error: errors.join(". "),
            })
          : i18n("generic_error")
      );
    } finally {
      styles.set("changed", false);
    }
  }

  <template>
    <EmailStylesEditor
      @fieldName={{@fieldName}}
      @save={{this.save}}
      @styles={{@styles}}
    />

    <div class="admin-footer">
      <div class="buttons">
        <DButton
          class="btn-primary"
          @action={{this.save}}
          @disabled={{this.saveDisabled}}
          @translatedLabel={{this.saveButtonText}}
        />
      </div>
    </div>
  </template>
}
