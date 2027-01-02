import Component from "@glimmer/component";
import { action } from "@ember/object";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import MemberOnboardingChecklist from "discourse/components/member-onboarding-checklist";
import { ajax, updateCsrfToken } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import discourseLater from "discourse/lib/later";
import dObserveIntersection from "discourse/ui-kit/modifiers/d-observe-intersection";

const CHECKLIST_URL = "/member-onboarding/checklist.json";
const SEEN_DWELL_MS = 1000;

export default class MemberOnboarding extends Component {
  @service currentUser;
  @service session;

  #seenTimer;

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#seenTimer);
  }

  @action
  async update(data) {
    const checklist = await ajax(CHECKLIST_URL, {
      type: "PUT",
      contentType: "application/json",
      data: JSON.stringify(data),
    });
    cancel(this.#seenTimer);
    this.currentUser.set("member_onboarding_checklist", checklist);
    return checklist;
  }

  @action
  trackVisibility({ isIntersecting }) {
    cancel(this.#seenTimer);
    if (isIntersecting && !this.currentUser.member_onboarding_checklist.seen) {
      this.#seenTimer = discourseLater(() => this.#record({}), SEEN_DWELL_MS);
    }
  }

  @action
  recordLinkClick(item, event) {
    if (event.type === "click" || event.button === 1) {
      this.#record({ clicked_item_id: item.id });
    }
  }

  async #record(data) {
    try {
      if (!this.session.csrfToken) {
        await updateCsrfToken();
      }
      const response = await fetch(getURL(CHECKLIST_URL), {
        method: "PUT",
        credentials: "same-origin",
        keepalive: true,
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": this.session.csrfToken,
        },
        body: JSON.stringify(data),
      });
      // A late impression must never replace a newer progress update.
      const current = this.currentUser.member_onboarding_checklist;
      if (response.ok && current && !current.seen) {
        cancel(this.#seenTimer);
        this.currentUser.set("member_onboarding_checklist", {
          ...current,
          seen: true,
        });
      }
    } catch {
      // Reporting failures must not interrupt checklist interactions.
    }
  }

  <template>
    <MemberOnboardingChecklist
      class="--above-content"
      @checklist={{this.currentUser.member_onboarding_checklist}}
      @onChange={{this.update}}
      @onLinkClick={{this.recordLinkClick}}
      {{dObserveIntersection this.trackVisibility threshold=0}}
    />
  </template>
}
