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
    this.currentUser.set("member_onboarding_checklist", checklist);
    return checklist;
  }

  @action
  trackVisibility({ isIntersecting }) {
    cancel(this.#seenTimer);
    if (isIntersecting && !this.currentUser.member_onboarding_checklist.seen) {
      this.#seenTimer = discourseLater(this.recordSeen, SEEN_DWELL_MS);
    }
  }

  @action
  async recordSeen() {
    try {
      await this.update({});
    } catch {
      // A failed impression must not interrupt checklist interactions.
    }
  }

  @action
  async recordLinkClick(item, event) {
    if (event.type === "auxclick" && event.button !== 1) {
      return;
    }
    try {
      if (!this.session.csrfToken) {
        await updateCsrfToken();
      }
      await fetch(getURL(CHECKLIST_URL), {
        method: "PUT",
        credentials: "same-origin",
        keepalive: true,
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": this.session.csrfToken,
        },
        body: JSON.stringify({ clicked_item_id: item.id }),
      });
    } catch {
      // Reporting failures must not interfere with following a link.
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
