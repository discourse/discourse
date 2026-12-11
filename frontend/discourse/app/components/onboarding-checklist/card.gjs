import { concat } from "@ember/helper";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dUniqueId from "discourse/ui-kit/helpers/d-unique-id";

const OnboardingChecklistCard = <template>
  {{#let (concat "onboarding-checklist-" (dUniqueId)) as |id|}}
    <section
      aria-labelledby={{concat id "-title"}}
      class="onboarding-checklist"
      ...attributes
    >
      <div class="onboarding-checklist__header">
        <div class="onboarding-checklist__header-text">
          <h2 class="onboarding-checklist__title" id={{concat id "-title"}}>
            {{dIcon "list" class="onboarding-checklist__title-icon"}}
            {{@title}}
          </h2>
          {{yield to="subtitle"}}
        </div>
        <div class="onboarding-checklist__header-actions">
          <DButton
            class="btn-transparent btn-minimize"
            @action={{@onToggle}}
            @ariaControls={{concat id "-content"}}
            @ariaExpanded={{not @minimized}}
            @disabled={{@toggleDisabled}}
            @icon={{if @minimized "angle-down" "angle-up"}}
            @translatedAriaLabel={{@toggleLabel}}
            @translatedTitle={{@toggleLabel}}
          />
          <DButton
            class="btn-transparent btn-close"
            @action={{@onDismiss}}
            @disabled={{@dismissDisabled}}
            @icon="xmark"
            @translatedAriaLabel={{@dismissLabel}}
            @translatedTitle={{@dismissLabel}}
          />
        </div>
      </div>
      {{#unless @minimized}}
        <div class="onboarding-checklist__content" id={{concat id "-content"}}>
          {{yield}}
        </div>
      {{/unless}}
    </section>
  {{/let}}
</template>;

export default OnboardingChecklistCard;
