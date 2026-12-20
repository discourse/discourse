import { LinkTo } from "@ember/routing";
import { i18n } from "discourse-i18n";
import { missingChoicesLink } from "../lib/missing-choice-links.js";

// A simple form card whose choice setting has nothing to choose yet offers
// to create the first option, as the module editor does.
const AiMissingChoicesFields = <template>
  {{#each @settings as |setting|}}
    {{#let (missingChoicesLink setting) as |createLink|}}
      {{#if createLink}}
        <div
          class="ai-feature-editor__missing-choices"
          data-setting={{setting.setting}}
        >
          <span class="ai-feature-editor__missing-choices-label">
            {{setting.humanized_name}}
          </span>
          <p>{{i18n createLink.descriptionKey}}</p>
          <LinkTo
            class="btn btn-primary btn-small"
            @query={{createLink.query}}
            @route={{createLink.route}}
          >{{i18n createLink.labelKey}}</LinkTo>
        </div>
      {{else}}
        <@field @setting={{setting}} />
      {{/if}}
    {{/let}}
  {{/each}}
</template>;

export default AiMissingChoicesFields;
