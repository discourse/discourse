import Component from "@glimmer/component";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { service } from "@ember/service";
import MemberOnboardingChecklist from "discourse/components/member-onboarding-checklist";
import { ajax, updateCsrfToken } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";

const CHECKLIST_URL = "/member-onboarding/checklist.json";

export default class MemberOnboarding extends Component {
  @service currentUser;
  @service session;

  @action
  async update(data) {
    const checklist = await this.#put(data);
    this.currentUser.set("member_onboarding_checklist", checklist);
    return checklist;
  }

  @action
  async recordSeen() {
    try {
      await this.#put({});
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
        body: JSON.stringify({ clicked_item_id: item.id, seen: true }),
      });
    } catch {
      // Reporting failures must not interfere with following a link.
    }
  }

  #put(data) {
    return ajax(CHECKLIST_URL, {
      type: "PUT",
      contentType: "application/json",
      data: JSON.stringify({ ...data, seen: true }),
    });
  }

  <template>
    <MemberOnboardingChecklist
      @checklist={{this.currentUser.member_onboarding_checklist}}
      @onChange={{this.update}}
      @onLinkClick={{this.recordLinkClick}}
      {{didInsert this.recordSeen}}
    />
  </template>
}
