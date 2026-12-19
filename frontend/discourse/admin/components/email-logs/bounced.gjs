import Component from "@glimmer/component";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import EmailLogsList from "discourse/admin/components/email-logs-list";
import IncomingEmailModal from "discourse/admin/components/modal/incoming-email";
import adminPageRouteName from "discourse/admin/helpers/admin-page-route-name";
import IncomingEmail from "discourse/admin/models/incoming-email";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const BOUNCED_HEADERS = [
  { key: "admin.email.user" },
  { key: "admin.email.to_address" },
  { key: "admin.email.bounced", colspan: "2" },
];

const BOUNCED_FILTERS = [
  {
    property: "filterUser",
    name: "user",
    placeholder: "admin.email.logs.filters.user_placeholder",
  },
  {
    property: "filterAddress",
    name: "address",
    placeholder: "admin.email.logs.filters.address_placeholder",
  },
  {
    property: "filterType",
    name: "type",
    placeholder: "admin.email.logs.filters.type_placeholder",
  },
];

export default class EmailLogsBounced extends Component {
  @service modal;

  @action
  async showIncomingEmail(id) {
    const model = await this.loadFromBounced(id);
    this.modal.show(IncomingEmailModal, { model });
  }

  @bind
  async loadFromBounced(id) {
    try {
      return await IncomingEmail.findByBounced(id);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <EmailLogsList
      @filters={{BOUNCED_FILTERS}}
      @headers={{BOUNCED_HEADERS}}
      @logType="bounced"
      @onShowEmail={{this.showIncomingEmail}}
      @status="bounced"
    >
      <:default
        as |emailLog ccThreshold sortWithAddressFilter handleShowIncomingEmail|
      >
        <tr data-test-email-log-row-id={{emailLog.id}}>
          <td>{{dFormatDate emailLog.created_at}}</td>
          <td>
            {{#if emailLog.user}}
              <span class="email-logs-user">
                <LinkTo
                  @model={{emailLog.user}}
                  @route={{adminPageRouteName "adminUser"}}
                >
                  {{dAvatar emailLog.user imageSize="tiny"}}
                  {{emailLog.user.username}}
                </LinkTo>
              </span>
            {{else}}
              &mdash;
            {{/if}}
          </td>
          <td>
            <a href="mailto:{{emailLog.to_address}}">{{emailLog.to_address}}</a>
          </td>
          <td>{{emailLog.email_type}}</td>
          <td class="email-details">
            {{#if emailLog.has_bounce_key}}
              <a
                href
                title={{i18n "admin.email.details_title"}}
                {{on "click" (fn handleShowIncomingEmail emailLog.id)}}
              >
                {{dIcon "circle-info"}}
              </a>
            {{/if}}
          </td>
        </tr>
      </:default>
    </EmailLogsList>
  </template>
}
