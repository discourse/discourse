import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

interface DSaveControlsSignature {
  Args: {
    /** Called when the save button is clicked. */
    action: () => unknown;

    /** The record being saved; the button is disabled while it saves. */
    model?: { isSaving?: boolean } | null;

    /**
     * Whether the last save succeeded. Set it to false when a save starts. A
     * value already true when the controls render is ignored until the save
     * button is clicked.
     */
    saved?: boolean;

    /** Whether the save button is disabled. */
    saveDisabled?: boolean;
  };

  Element: HTMLDivElement;

  Blocks: {
    /** Rendered after the save button and its confirmation. */
    default: [];
  };
}

export default class DSaveControls extends Component<DSaveControlsSignature> {
  // Callers keep `saved` on a singleton controller, so a success from an
  // earlier visit is still set when the page renders again
  #hideSaved = tracked(Boolean(this.args.saved));

  get showSaved() {
    return this.args.saved && !this.#hideSaved.value;
  }

  @action
  save() {
    this.#hideSaved.value = false;
    return this.args.action();
  }

  <template>
    <div class="controls save-button" ...attributes>
      <DButton
        class="btn-primary save-changes"
        @action={{this.save}}
        @disabled={{or @model.isSaving @saveDisabled}}
        @label={{if @model.isSaving "saving" "save"}}
      />
      {{#if this.showSaved}}
        <span class="saved">{{i18n "saved"}}</span>
      {{/if}}

      {{yield}}
    </div>
  </template>
}
