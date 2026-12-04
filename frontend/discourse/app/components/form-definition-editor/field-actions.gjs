import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default <template>
  <div
    aria-label={{i18n "form_definition.field_actions" label=@label}}
    class="form-definition-editor__field-actions"
    role="group"
  >
    {{#if (or @onMoveUp @onMoveDown)}}
      <DButton
        class="btn-default btn-small"
        data-field-action="up"
        @action={{@onMoveUp}}
        @disabled={{not @onMoveUp}}
        @icon="arrow-up"
        @title="reorder.move_up"
      />
      <DButton
        class="btn-default btn-small"
        data-field-action="down"
        @action={{@onMoveDown}}
        @disabled={{not @onMoveDown}}
        @icon="arrow-down"
        @title="reorder.move_down"
      />
    {{/if}}
    <DButton
      class="btn-default btn-small --danger"
      data-field-action="remove"
      @action={{@onRemove}}
      @disabled={{not @onRemove}}
      @icon="trash-can"
      @title="form_definition.delete_field"
    />
  </div>
</template>
