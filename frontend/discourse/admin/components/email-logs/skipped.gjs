import { LinkTo } from "@ember/routing";
import EmailLogsList from "discourse/admin/components/email-logs-list";
import adminPageRouteName from "discourse/admin/helpers/admin-page-route-name";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";

const SKIPPED_HEADERS = [
  { key: "admin.email.user" },
  { key: "admin.email.to_address" },
  { key: "admin.email.email_type" },
  { key: "admin.email.skipped_reason" },
];

const SKIPPED_FILTERS = [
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

const EmailLogsSkipped = <template>
  <EmailLogsList
    @filters={{SKIPPED_FILTERS}}
    @headers={{SKIPPED_HEADERS}}
    @logType="skipped"
    @status="skipped"
  >
    <:default as |emailLog|>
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
        <td>
          <div class="overflow-ellipsis" title={{emailLog.skipped_reason}}>
            {{emailLog.skipped_reason}}
          </div>
        </td>
      </tr>
    </:default>
  </EmailLogsList>
</template>;

export default EmailLogsSkipped;
