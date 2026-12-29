import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import discourseLater from "discourse/lib/later";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DModal from "discourse/ui-kit/d-modal";

// Most modals load faster than this, so they open without a loading state first.
const LOADING_DELAY_MS = 150;

class ModalLoading extends Component {
  @tracked visible = false;

  timer = discourseLater(() => (this.visible = true), LOADING_DELAY_MS);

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

  @action
  closeModal(data) {
    this.modal.close(data);
  }

  <template>
    <div
      class="modal-container"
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
          <ModalLoading @closeModal={{this.closeModal}} />
        {{/if}}
      {{/each}}
    {{/if}}
  </template>
}
