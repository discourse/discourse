import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import discourseLater from "discourse/lib/later";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DFlashMessage from "discourse/ui-kit/d-flash-message";
import DModal from "discourse/ui-kit/d-modal";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

// Most modals load faster than this, so they open without a loading state first.
const LOADING_DELAY_MS = 150;

class ModalLoading extends Component {
  @tracked visible = false;

  timer = discourseLater(() => {
    this.visible = true;
    this.args.onShow();
  }, LOADING_DELAY_MS);

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.timer);
  }

  <template>
    {{#if this.visible}}
      <DModal class="d-modal--loading" @closeModal={{@closeModal}}>
        <DConditionalLoadingSpinner @condition={{true}} />
      </DModal>
    {{/if}}
  </template>
}

export default class ModalContainer extends Component {
  @service modal;

  @tracked placeholderShownFor;

  // The modal takes over from its loading placeholder, so it shouldn't animate in again.
  get replacesPlaceholder() {
    return (
      !!this.placeholderShownFor &&
      this.placeholderShownFor === this.modal.activeModal
    );
  }

  @action
  closeModal(data) {
    this.modal.close(data);
  }

  @action
  placeholderShown() {
    this.placeholderShownFor = this.modal.activeModal;
  }

  <template>
    <div
      class={{dConcatClass
        "modal-container"
        (if this.replacesPlaceholder "--replaces-placeholder")
      }}
      {{didInsert this.modal.setContainerElement}}
    ></div>

    {{#if this.modal.activeModal}}
      {{#each (array this.modal.activeModal) as |activeModal|}}
        {{! #each ensures that the activeModal component/model are updated atomically }}
        {{#if activeModal.component}}
          <activeModal.component
            @closeModal={{this.closeModal}}
            @model={{activeModal.opts.model}}
          />
        {{else if activeModal.loadError}}
          <DModal class="d-modal--load-error" @closeModal={{this.closeModal}}>
            <DFlashMessage
              role="alert"
              @flash={{i18n "generic_error"}}
              @type="error"
            />
          </DModal>
        {{else}}
          <ModalLoading
            @closeModal={{this.closeModal}}
            @onShow={{this.placeholderShown}}
          />
        {{/if}}
      {{/each}}
    {{/if}}
  </template>
}
