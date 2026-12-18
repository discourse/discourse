import Component from "@glimmer/component";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import discourseLater from "discourse/lib/later";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DModal from "discourse/ui-kit/d-modal";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

// Most modals load faster than this, so they open without a loading state first.
const LOADING_DELAY_MS = 150;

class ModalLoading extends Component {
  timer = discourseLater(
    () => (this.args.activeModal.placeholderShown = true),
    LOADING_DELAY_MS
  );

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.timer);
  }

  <template>
    {{#if @activeModal.loadError}}
      <DModal
        class="d-modal--load-error"
        @closeModal={{@closeModal}}
        @flash={{i18n "generic_error"}}
        @flashType="error"
      />
    {{else if @activeModal.placeholderShown}}
      <DModal class="d-modal--loading" @closeModal={{@closeModal}}>
        <DConditionalLoadingSpinner @condition={{true}} />
      </DModal>
    {{/if}}
  </template>
}

export default class ModalContainer extends Component {
  @service modal;

  @action
  closeModal(data) {
    this.modal.close(data);
  }

  <template>
    <div
      class={{dConcatClass
        "modal-container"
        (if this.modal.activeModal.placeholderShown "--replaces-placeholder")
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
        {{else}}
          <ModalLoading
            @activeModal={{activeModal}}
            @closeModal={{this.closeModal}}
          />
        {{/if}}
      {{/each}}
    {{/if}}
  </template>
}
