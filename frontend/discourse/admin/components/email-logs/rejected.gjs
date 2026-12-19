import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import EmailLogsList from "discourse/admin/components/email-logs-list";
import IncomingEmailModal from "discourse/admin/components/modal/incoming-email";
import IncomingEmail from "discourse/admin/models/incoming-email";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";

const REJECTED_HEADERS = [
  { key: "admin.email.incoming_emails.from_address" },
  { key: "admin.email.incoming_emails.to_addresses" },
  { key: "admin.email.incoming_emails.subject" },
  { key: "admin.email.incoming_emails.error", colspan: "2" },
];

const REJECTED_FILTERS = [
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
  {
    property: "filterError",
    name: "error",
    placeholder: "admin.email.incoming_emails.filters.error_placeholder",
  },
];

// Today's rejected email log (/admin/email-logs/rejected), also embedded in its
// feature tab.
export default class EmailLogsRejected extends Component {
  @service modal;

  @action
  async showIncomingEmail(id) {
    const model = await IncomingEmail.find(id);
    this.modal.show(IncomingEmailModal, { model });
  }

  <template>
    <EmailLogsList
      @filters={{REJECTED_FILTERS}}
      @headers={{REJECTED_HEADERS}}
      @logType="rejected"
      @onShowEmail={{this.showIncomingEmail}}
      @sourceModel={{IncomingEmail}}
      @status="rejected"
    >
      <:default
        as |emailLog ccThreshold sortWithAddressFilter handleShowIncomingEmail|
      >
        <tr data-test-email-log-row-id={{emailLog.id}}>
          <td>{{dFormatDate emailLog.created_at}}</td>
          <td>{{emailLog.from_address}}</td>
          <td>{{emailLog.to_addresses}}</td>
          <td>
            {{emailLog.subject}}
          </td>
          <td>
            <a
              class="incoming-email-link"
              href
              {{on "click" (fn handleShowIncomingEmail emailLog.id)}}
            >
              {{emailLog.error}}
            </a>
          </td>
        </tr>
      </:default>
    </EmailLogsList>
  </template>
}
