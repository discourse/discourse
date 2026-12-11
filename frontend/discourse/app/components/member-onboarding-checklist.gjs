import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import OnboardingChecklistCard from "discourse/components/onboarding-checklist/card";
import OnboardingChecklistStep from "discourse/components/onboarding-checklist/step";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { prefersReducedMotion } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import DConfetti from "discourse/ui-kit/d-confetti";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

const COMPLETION_DURATION_MS = 3000;
const DISMISSAL_DURATION_MS = 300;

async function finished(animation) {
  try {
    await animation.finished;
    return true;
  } catch {
    return false;
  }
}

function isComplete(checklist) {
  return checklist.completed_ids.length === checklist.items.length;
}

function progressLabel(checklist) {
  return i18n("member_onboarding.progress", {
    count: checklist.completed_ids.length,
    total: checklist.items.length,
  });
}

export default class MemberOnboardingChecklist extends Component {
  @service a11y;

  @tracked saving = false;

  #countdown;
  #fade;
  #phase = tracked(null);
  #root;

  willDestroy() {
    super.willDestroy(...arguments);
    this.#countdown?.cancel();
    this.#fade?.cancel();
  }

  get visible() {
    return (
      this.args.checklist?.items.length &&
      (!this.args.checklist.dismissed || this.completing)
    );
  }

  get items() {
    return this.args.checklist.items.map((item) => ({
      ...item,
      href: getURL(item.url),
      complete: this.args.checklist.completed_ids.includes(item.id),
    }));
  }

  get phase() {
    return isComplete(this.args.checklist) ? this.#phase.value : null;
  }

  get completing() {
    return this.phase !== null;
  }

  get dismissing() {
    return this.phase === "dismissing";
  }

  get progress() {
    return progressLabel(this.args.checklist);
  }

  @action
  linkClicked(item, event) {
    this.args.onLinkClick?.(item, event);
  }

  @action
  registerRoot(element) {
    this.#root = element;
  }

  @action
  async startCountdown(element) {
    this.#countdown?.cancel();
    const countdown = (this.#countdown = element.animate(
      [{ transform: "scaleX(1)" }, { transform: "scaleX(0)" }],
      {
        duration: COMPLETION_DURATION_MS,
        easing: prefersReducedMotion() ? "steps(3, end)" : "linear",
        fill: "forwards",
      }
    ));
    if ((await finished(countdown)) && countdown === this.#countdown) {
      this.dismissCompletion();
    }
  }

  @action
  async dismissCompletion() {
    if (this.phase !== "celebrating") {
      return;
    }
    this.#countdown.pause();
    this.#phase.value = "dismissing";
    const fade = (this.#fade = this.#root.animate(
      [{ opacity: 1 }, { opacity: 0 }],
      {
        duration: prefersReducedMotion() ? 0 : DISMISSAL_DURATION_MS,
        easing: "ease",
        fill: "forwards",
      }
    ));
    if ((await finished(fade)) && fade === this.#fade) {
      this.#countdown.cancel();
      this.#phase.value = null;
    }
  }

  @action
  toggleItem(item) {
    return this.#save({ item_id: item.id, completed: !item.complete });
  }

  @action
  toggleMinimized() {
    return this.#save({ minimized: !this.args.checklist.minimized });
  }

  @action
  dismiss() {
    return this.#save({ dismissed: true });
  }

  async #save(data) {
    this.saving = true;
    const wasComplete = isComplete(this.args.checklist);
    try {
      const checklist = await this.args.onChange(data);
      const celebrating = !wasComplete && isComplete(checklist);
      this.#phase.value = celebrating ? "celebrating" : null;
      this.a11y.announce(
        celebrating
          ? i18n("member_onboarding.complete")
          : progressLabel(checklist)
      );
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    {{#if this.visible}}
      <div
        class={{dConcatClass
          "member-onboarding-checklist"
          (if this.dismissing "--dismissing")
        }}
        ...attributes
        {{didInsert this.registerRoot}}
      >
        <OnboardingChecklistCard
          @dismissDisabled={{or this.saving this.dismissing}}
          @dismissLabel={{i18n "member_onboarding.dismiss"}}
          @minimized={{@checklist.minimized}}
          @onDismiss={{if this.completing this.dismissCompletion this.dismiss}}
          @onToggle={{this.toggleMinimized}}
          @title={{i18n "member_onboarding.title"}}
          @toggleDisabled={{or this.saving this.completing}}
          @toggleLabel={{i18n
            (if
              @checklist.minimized
              "member_onboarding.expand"
              "member_onboarding.minimize"
            )
          }}
        >
          <:subtitle>
            <label class="member-onboarding-checklist__progress">
              {{this.progress}}
              <progress
                class="member-onboarding-checklist__progress-bar"
                max={{@checklist.items.length}}
                value={{@checklist.completed_ids.length}}
              >{{this.progress}}</progress>
            </label>
          </:subtitle>
          <:default>
            {{#if this.completing}}
              <p class="member-onboarding-checklist__celebration">{{i18n
                  "member_onboarding.complete"
                }}</p>
              <div class="member-onboarding-checklist__completion-actions">
                <DButton
                  class="btn-default member-onboarding-checklist__close"
                  @action={{this.dismissCompletion}}
                  @disabled={{this.dismissing}}
                  @label="member_onboarding.dismiss_completion"
                  {{dAutoFocus}}
                />
                <div
                  aria-hidden="true"
                  class="member-onboarding-checklist__countdown"
                >
                  <div
                    class="member-onboarding-checklist__countdown-bar"
                    {{didInsert this.startCountdown}}
                  ></div>
                </div>
              </div>
            {{else}}
              {{#each this.items key="id" as |item|}}
                <OnboardingChecklistStep
                  @completed={{item.complete}}
                  @description={{item.description}}
                  @disabled={{this.saving}}
                  @onToggle={{fn this.toggleItem item}}
                  @title={{item.title}}
                >
                  <DButton
                    class={{dConcatClass
                      "btn-transparent btn-small btn-link"
                      (if item.complete "--completed")
                    }}
                    rel={{if @openLinksInNewTab "noopener noreferrer"}}
                    target={{if @openLinksInNewTab "_blank"}}
                    @href={{item.href}}
                    @translatedLabel={{item.button_text}}
                    {{on "click" (fn this.linkClicked item)}}
                    {{on "auxclick" (fn this.linkClicked item)}}
                  />
                </OnboardingChecklistStep>
              {{/each}}
            {{/if}}
          </:default>
        </OnboardingChecklistCard>
        {{#if this.completing}}
          <DConfetti class="member-onboarding-checklist__confetti" />
        {{/if}}
      </div>
    {{/if}}
  </template>
}
