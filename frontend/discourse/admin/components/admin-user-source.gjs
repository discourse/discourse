import DTooltip from "discourse/float-kit/components/d-tooltip";

export default <template>
  <div class="admin-user-source" ...attributes>
    {{#if @source.url}}
      <a
        class={{@labelClass}}
        href={{@source.url}}
        title={{or @source.note @source.label}}
      >{{@source.label}}</a>
    {{else if @source.note}}
      <DTooltip
        class={{@labelClass}}
        @content={{@source.note}}
        @label={{@source.label}}
      />
    {{else}}
      <span
        class={{@labelClass}}
        title={{@source.label}}
      >{{@source.label}}</span>
    {{/if}}
  </div>
</template>
