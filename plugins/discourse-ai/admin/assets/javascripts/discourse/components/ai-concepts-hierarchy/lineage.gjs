import { fn } from "@ember/helper";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const Lineage = <template>
  <nav
    aria-label={{i18n "discourse_ai.concepts.hierarchy.lineage_label"}}
    class="ai-concepts-lineage"
    ...attributes
  >
    {{#if @onReset}}
      <DButton
        class="btn-link ai-concepts-lineage__reset"
        @action={{@onReset}}
        @label={{@resetLabel}}
      />
      {{dIcon "angle-right" class="ai-concepts-lineage__separator"}}
    {{/if}}
    {{#each @node.ancestors key="id" as |ancestor|}}
      <DButton
        class="btn-link ai-concepts-lineage__ancestor"
        @action={{fn @onSelect ancestor}}
        @translatedLabel={{ancestor.name}}
      />
      {{dIcon "angle-right" class="ai-concepts-lineage__separator"}}
    {{/each}}
    <span class="ai-concepts-lineage__current">{{@node.name}}</span>
  </nav>
</template>;

export default Lineage;
