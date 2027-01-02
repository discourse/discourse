import { concat } from "@ember/helper";
import { i18n } from "discourse-i18n";
import StyleguideExample from "discourse/plugins/styleguide/discourse/components/styleguide-example";
import BurstExample from "../../examples/atoms/confetti/burst.gjs";
import burstSource from "../../examples/atoms/confetti/burst?source=file";

const KEY = "styleguide.sections.confetti";

export default <template>
  <p class="section-description">
    {{i18n (concat KEY ".description")}}
  </p>

  <StyleguideExample
    @code={{burstSource}}
    @description={{i18n (concat KEY ".burst_description")}}
    @kind="component"
    @note={{i18n (concat KEY ".burst_note")}}
    @title={{i18n (concat KEY ".burst_example")}}
    @tryThis={{i18n (concat KEY ".burst_try_this")}}
  >
    <BurstExample />
  </StyleguideExample>
</template>
