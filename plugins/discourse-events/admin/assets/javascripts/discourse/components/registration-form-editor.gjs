import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import BackButton from "discourse/components/back-button";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";
import EventRegistrationFormEditor from "discourse/plugins/discourse-events/discourse/components/event-registration-form-editor";

export default class RegistrationFormEditor extends Component {
  @service router;

  @action
  returnToLibrary() {
    this.router.transitionTo(
      "adminPlugins.show.discourse-events-registration-forms.index"
    );
  }

  <template>
    <BackButton
      @route="adminPlugins.show.discourse-events-registration-forms.index"
    />
    <section class="event-registration-form-editor">
      <DPageSubheader
        @titleLabel={{if
          @record.id
          (i18n "event_registration.library.edit")
          (i18n "event_registration.library.new")
        }}
      />
      <EventRegistrationFormEditor
        @onFinished={{this.returnToLibrary}}
        @record={{@record}}
      />
    </section>
  </template>
}
