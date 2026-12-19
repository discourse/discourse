import Component from "@glimmer/component";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";

export default class ZoomRegistrationButton extends Component {
  @service currentUser;
  @service discoursePostEventApi;

  get full() {
    const event = this.args.event;
    return event.atCapacity && event.watchingInvitee?.status !== "going";
  }

  get disabled() {
    return (
      this.full || (this.currentUser && !this.args.event.canUpdateAttendance)
    );
  }

  get label() {
    if (this.full) {
      return "discourse_post_event.models.event.full";
    }
    return this.currentUser
      ? "discourse_events.livestream.zoom.register_to_join"
      : "discourse_events.livestream.zoom.login_to_register";
  }

  @action
  async register() {
    if (!this.currentUser) {
      return getOwner(this).lookup("route:application").send("showLogin");
    }

    const event = this.args.event;
    try {
      const submitted = await this.discoursePostEventApi.rsvp(event, {
        status: "going",
        recurring: event.watchingInvitee?.recurring ?? false,
      });
      if (submitted) {
        await this.args.onRegistered();
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DButton
      class="btn-primary"
      ...attributes
      @action={{this.register}}
      @disabled={{this.disabled}}
      @icon="pencil"
      @label={{this.label}}
    />
  </template>
}
