import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { externalAgentText as t } from "../../lib/external-ai-agent.js";

export default class AiExternalAgentDisconnect extends Component {
  @tracked disconnecting = false;

  formData = { revoke_api_keys: false };

  @action
  async submit(data) {
    this.disconnecting = true;
    try {
      await this.args.model.onDisconnect(data.revoke_api_keys);
    } catch (error) {
      popupAjaxError(error);
      return;
    } finally {
      this.disconnecting = false;
    }
    this.args.closeModal();
  }

  <template>
    <DModal
      class="ai-external-agent-disconnect"
      @closeModal={{@closeModal}}
      @title={{t "disconnect"}}
    >
      <:body>
        <p>{{if
            @model.count
            (t "disconnect_confirm_with_keys")
            (t "disconnect_confirm")
          }}</p>
        <Form @data={{this.formData}} @onSubmit={{this.submit}} as |form|>
          {{#if @model.count}}
            <form.Field
              @name="revoke_api_keys"
              @title={{t "revoke_keys" count=@model.count}}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>
          {{/if}}
          <form.Actions>
            <form.Button
              class="btn-danger"
              type="submit"
              @isLoading={{this.disconnecting}}
              @label="discourse_ai.ai_agent.external.disconnect"
            />
            <DModalCancel @close={{@closeModal}} />
          </form.Actions>
        </Form>
      </:body>
    </DModal>
  </template>
}
