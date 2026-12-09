import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { cancel, later } from "@ember/runloop";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { prefersReducedMotion } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

const COMPLETION_DURATION_MS = 3000;
const DISMISSAL_TRANSITION_MS = 300;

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
  confetti = Array.from({ length: 18 }, (_, index) => index);

  #completionTimer;
  #countdownAnimation;
  @tracked _phase = null;

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#completionTimer);
    this.#countdownAnimation?.cancel();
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
    return isComplete(this.args.checklist) ? this._phase : null;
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
  startCountdown(element) {
    this.#countdownAnimation?.cancel();
    this.#countdownAnimation = element.animate(
      [{ transform: "scaleX(1)" }, { transform: "scaleX(0)" }],
      {
        duration: COMPLETION_DURATION_MS,
        easing: prefersReducedMotion() ? "steps(3, end)" : "linear",
        fill: "forwards",
      }
    );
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
    if (this.completing) {
      this.#beginDismissal();
      return;
    }
    return this.#save({ dismissed: true });
  }

  #beginDismissal() {
    if (this.phase !== "celebrating") {
      return;
    }
    cancel(this.#completionTimer);
    this.#countdownAnimation?.pause();
    if (prefersReducedMotion()) {
      this.#finishCompletion();
      return;
    }
    this._phase = "dismissing";
    this.#completionTimer = later(
      () => this.#finishCompletion(),
      DISMISSAL_TRANSITION_MS
    );
  }

  #finishCompletion() {
    cancel(this.#completionTimer);
    this.#countdownAnimation?.cancel();
    this._phase = null;
  }

  async #save(data) {
    this.saving = true;
    const wasComplete = isComplete(this.args.checklist);
    try {
      const checklist = await this.args.onChange(data);
      const celebrating = !wasComplete && isComplete(checklist);
      cancel(this.#completionTimer);
      this._phase = celebrating ? "celebrating" : null;
      if (celebrating) {
        this.#completionTimer = later(
          () => this.#beginDismissal(),
          COMPLETION_DURATION_MS
        );
      }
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
      <section
        aria-labelledby="member-onboarding-checklist-title"
        class={{dConcatClass
          "member-onboarding-checklist"
          (if this.dismissing "--dismissing")
        }}
        ...attributes
      >
        <header class="member-onboarding-checklist__header">
          <h2 id="member-onboarding-checklist-title">
            {{dIcon "list"}}
            {{i18n "member_onboarding.title"}}
          </h2>
          <DButton
            aria-controls="member-onboarding-checklist-items"
            aria-expanded={{if
              (or @checklist.minimized this.completing)
              "false"
              "true"
            }}
            class="btn-transparent member-onboarding-checklist__minimize"
            @action={{this.toggleMinimized}}
            @disabled={{or this.saving this.completing}}
            @icon={{if @checklist.minimized "chevron-down" "chevron-up"}}
            @title={{if
              @checklist.minimized
              "member_onboarding.expand"
              "member_onboarding.minimize"
            }}
          />
          <DButton
            class="btn-transparent member-onboarding-checklist__dismiss"
            @action={{this.dismiss}}
            @disabled={{or this.saving this.dismissing}}
            @icon="xmark"
            @title="member_onboarding.dismiss"
          />
          <label class="member-onboarding-checklist__progress">
            {{this.progress}}
            <progress
              max={{@checklist.items.length}}
              value={{@checklist.completed_ids.length}}
            >{{this.progress}}</progress>
          </label>
        </header>
        {{#if this.completing}}
          <p class="member-onboarding-checklist__celebration">{{i18n
              "member_onboarding.complete"
            }}</p>
          <div class="member-onboarding-checklist__completion-actions">
            <DButton
              class="btn-default member-onboarding-checklist__close"
              @action={{this.dismiss}}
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
          <div aria-hidden="true" class="member-onboarding-checklist__confetti">
            {{#each this.confetti}}<span></span>{{/each}}
          </div>
        {{/if}}
        <ul
          class="member-onboarding-checklist__items"
          hidden={{or @checklist.minimized this.completing}}
          id="member-onboarding-checklist-items"
        >
          {{#each this.items key="id" as |item|}}
            <li
              class={{dConcatClass
                "member-onboarding-checklist__item"
                (if item.complete "--complete")
              }}
            >
              <DButton
                aria-pressed={{if item.complete "true" "false"}}
                class="btn-transparent member-onboarding-checklist__check"
                @action={{fn this.toggleItem item}}
                @disabled={{this.saving}}
                @icon={{if item.complete "circle-check" "far-circle"}}
                @translatedTitle={{item.title}}
              />
              <strong
                class="member-onboarding-checklist__title"
              >{{item.title}}</strong>
              <p
                class="member-onboarding-checklist__description"
              >{{item.description}}</p>
              <a
                class="btn btn-transparent btn-small btn-link member-onboarding-checklist__action"
                href={{item.href}}
                rel={{if @openLinksInNewTab "noopener noreferrer"}}
                target={{if @openLinksInNewTab "_blank"}}
                {{on "click" (fn this.linkClicked item)}}
                {{on "auxclick" (fn this.linkClicked item)}}
              >{{item.button_text}}</a>
            </li>
          {{/each}}
        </ul>
      </section>
    {{/if}}
  </template>
}
