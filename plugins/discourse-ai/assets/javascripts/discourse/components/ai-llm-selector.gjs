import { hash } from "@ember/helper";
import ComboBox from "discourse/select-kit/components/combo-box";

const AiLlmSelector = <template>
  <ComboBox
    ...attributes
    @content={{@llms}}
    @onChange={{@onChange}}
    @options={{hash
      filterable=true
      none=(or @noneLabel "discourse_ai.ai_agent.no_llm_selected")
    }}
    @value={{@value}}
  />
</template>;

export default AiLlmSelector;
