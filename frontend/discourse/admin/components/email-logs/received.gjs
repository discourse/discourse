import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import EmailLogsList from "discourse/admin/components/email-logs-list";
import IncomingEmailModal from "discourse/admin/components/modal/incoming-email";
import IncomingEmail from "discourse/admin/models/incoming-email";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";

const RECEIVED_HEADERS = [
  { key: "admin.email.incoming_emails.from_address" },
  { key: "admin.email.incoming_emails.to_addresses" },
  { key: "admin.email.incoming_emails.subject" },
];

const RECEIVED_FILTERS = [
  {
    property: "filterFrom",
    name: "from",
    placeholder: "admin.email.incoming_emails.filters.from_placeholder",
  },
  {
    property: "filterTo",
    name: "to",
    placeholder: "admin.email.incoming_emails.filters.to_placeholder",
  },
  {
    property: "filterSubject",
    name: "subject",
    placeholder: "admin.email.incoming_emails.filters.subject_placeholder",
  },
];

// Today's received email log (/admin/email-logs/received), also embedded in its
// feature tab.
export default class EmailLogsReceived extends Component {
  @service modal;

  @action
  async showIncomingEmail(id) {
    const model = await IncomingEmail.find(id);
    this.modal.show(IncomingEmailModal, { model });
  }

  <template>
    <EmailLogsList
      @filters={{RECEIVED_FILTERS}}
      @headers={{RECEIVED_HEADERS}}
      @logType="received"
      @onShowEmail={{this.showIncomingEmail}}
      @sourceModel={{IncomingEmail}}
      @status="received"
    >
      <:default as |emailLog|>
        <tr data-test-email-log-row-id={{emailLog.id}}>
          <td>{{dFormatDate emailLog.created_at}}</td>
          <td>{{emailLog.from_address}}</td>
          <td>{{emailLog.to_addresses}}</td>
          <td>
            {{#if emailLog.post_url}}
              <a href={{emailLog.post_url}}>
                {{emailLog.subject}}
              </a>
            {{else}}
              {{emailLog.subject}}
            {{/if}}
          </td>
        </tr>
      </:default>
    </EmailLogsList>
  </template>
}
