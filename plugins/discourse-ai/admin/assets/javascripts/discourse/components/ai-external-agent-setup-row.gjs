import dIcon from "discourse/ui-kit/helpers/d-icon";

export default <template>
  <li class="ai-external-agent-setup__item" ...attributes>
    <span class="ai-external-agent-setup__icon {{@state}}">{{dIcon
        @icon
      }}</span>
    <div class="ai-external-agent-setup__body">
      <div class="ai-external-agent-setup__title">{{@title}}</div>
      <div class="ai-external-agent-setup__detail">{{yield to="detail"}}</div>
    </div>
    {{#if (has-block "actions")}}
      <div class="ai-external-agent-setup__actions">{{yield to="actions"}}</div>
    {{/if}}
    {{yield to="below"}}
  </li>
</template>
