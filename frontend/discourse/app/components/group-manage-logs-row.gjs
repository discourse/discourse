import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import { i18n } from "discourse-i18n";

const UserCell = <template>
  <td class="d-table__cell --detail">
    {{#if @user}}
      <span class="d-table__mobile-label">{{@label}}</span>
      <span class="d-table__value-wrapper">
        {{dAvatar @user imageSize="tiny"}}
        {{@user.username}}
      </span>
    {{/if}}
  </td>
</template>;

export default class GroupManageLogsRow extends Component {
  @tracked expandDetails = false;

  @action
  toggleDetails() {
    this.expandDetails = !this.expandDetails;
  }

  <template>
    <tr class="d-table__row">
      <td class="d-table__cell --overview">{{@log.actionTitle}}</td>
      <UserCell
        @label={{i18n "groups.manage.logs.acting_user"}}
        @user={{@log.acting_user}}
      />
      <UserCell
        @label={{i18n "groups.manage.logs.target_user"}}
        @user={{@log.target_user}}
      />
      <td class="d-table__cell --detail">
        {{#if @log.subject}}
          <span class="d-table__mobile-label">{{i18n
              "groups.manage.logs.subject"
            }}</span>
          {{@log.subject}}
        {{/if}}
      </td>
      <td class="d-table__cell --detail">
        <span class="d-table__mobile-label">{{i18n
            "groups.manage.logs.when"
          }}</span>
        {{dAgeWithTooltip @log.created_at format="medium"}}
      </td>
      <td class="d-table__cell --controls">
        {{#if (or @log.prev_value @log.new_value)}}
          <DButton
            aria-expanded={{if this.expandDetails "true" "false"}}
            class="btn-flat"
            @action={{this.toggleDetails}}
            @icon={{if this.expandDetails "angle-up" "angle-down"}}
            @title="groups.manage.logs.details"
          />
        {{/if}}
      </td>
    </tr>

    {{#if this.expandDetails}}
      <tr class="d-table__row group-manage-logs__details">
        <td class="d-table__cell" colspan="6">
          <p>
            <strong>{{i18n "groups.manage.logs.from"}}</strong>:
            <code>{{@log.prev_value}}</code>
          </p>
          <p>
            <strong>{{i18n "groups.manage.logs.to"}}</strong>:
            <code>{{@log.new_value}}</code>
          </p>
        </td>
      </tr>
    {{/if}}
  </template>
}
