import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";

const OnboardingChecklistStep = <template>
  <div class="onboarding-step" ...attributes>
    <div class="onboarding-step__checkbox">
      {{#if @onToggle}}
        <DButton
          class={{dConcatClass
            "btn-transparent onboarding-step__toggle"
            (if @completed "--completed")
          }}
          @action={{@onToggle}}
          @ariaPressed={{if @completed true false}}
          @disabled={{@disabled}}
          @icon={{if @completed "circle-check" "far-circle"}}
          @translatedTitle={{@title}}
        />
      {{else}}
        {{~dIcon
          (if @completed "circle-check" "far-circle")
          class=(dConcatClass
            "onboarding-step__checkbox-icon" (if @completed "--completed")
          )
        }}
      {{/if}}
      <span class="onboarding-step__title">{{@title}}</span>
    </div>
    {{#if @description}}
      <div class="onboarding-step__description">{{@description}}</div>
    {{/if}}
    <div class="onboarding-step__action">{{yield}}</div>
  </div>
</template>;

export default OnboardingChecklistStep;
