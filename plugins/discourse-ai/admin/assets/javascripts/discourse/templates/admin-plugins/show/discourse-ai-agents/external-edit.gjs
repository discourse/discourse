import { array } from "@ember/helper";
import AiExternalAgentEditor from "../../../../components/ai-external-agent-editor.gjs";

export default <template>
  {{#each (array @model) key="agent.id" as |model|}}
    <AiExternalAgentEditor @model={{model}} />
  {{/each}}
</template>
