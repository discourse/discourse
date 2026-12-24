import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DHighlightedCode from "discourse/ui-kit/d-highlighted-code";
import DPill from "discourse/ui-kit/d-pill";
import DUserLink from "discourse/ui-kit/d-user-link";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import { i18n } from "discourse-i18n";

export default class QueryHistory extends Component {
  @service dialog;
  @service router;
  @service toasts;

  @tracked expanded = [];

  isExpanded = (version) => this.expanded.includes(version.version_number);

  @action
  restore(version) {
    const number = version.version_number;

    this.dialog.yesNoConfirm({
      message: i18n("explorer.history.restore_confirm", { number }),
      didConfirm: async () => {
        try {
          await ajax(
            `/admin/plugins/discourse-data-explorer/queries/${this.args.query.id}/versions/${number}/restore`,
            { type: "POST" }
          );
          this.toasts.success({
            duration: "short",
            data: { message: i18n("explorer.history.restored", { number }) },
          });
          this.router.transitionTo(
            "adminPlugins.show.explorer.edit",
            this.args.query.id
          );
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  @action
  toggle(version) {
    const number = version.version_number;

    this.expanded = this.isExpanded(version)
      ? this.expanded.filter((expanded) => expanded !== number)
      : [...this.expanded, number];
  }

  <template>
    {{#if @versions.length}}
      <table class="d-table query-history">
        <thead class="d-table__header">
          <tr class="d-table__row">
            <th class="d-table__header-cell">
              {{i18n "explorer.history.version_column"}}
            </th>
            <th class="d-table__header-cell">
              {{i18n "explorer.history.changed_by"}}
            </th>
            <th class="d-table__header-cell">
              {{i18n "explorer.history.changed_at"}}
            </th>
            <th class="d-table__header-cell">
              {{i18n "explorer.history.runs"}}
            </th>
            <th class="d-table__header-cell"></th>
          </tr>
        </thead>
        <tbody class="d-table__body">
          {{#each @versions as |version index|}}
            <tr
              class="d-table__row query-history__version"
              data-version={{version.version_number}}
            >
              <td class="d-table__cell --overview">
                <span class="d-table__overview-name">
                  {{i18n
                    "explorer.history.version"
                    number=version.version_number
                  }}
                </span>
                {{#if (eq index 0)}}
                  <DPill
                    @label={{i18n "explorer.history.current"}}
                    @type="success"
                  />
                {{/if}}
              </td>
              <td class="d-table__cell --detail">
                <div class="d-table__mobile-label">
                  {{i18n "explorer.history.changed_by"}}
                </div>
                {{#if version.user}}
                  <DUserLink
                    class="query-history__author"
                    @user={{version.user}}
                  >
                    {{dAvatar version.user imageSize="tiny"}}
                    <span>{{version.user.username}}</span>
                  </DUserLink>
                {{/if}}
              </td>
              <td class="d-table__cell --detail">
                <div class="d-table__mobile-label">
                  {{i18n "explorer.history.changed_at"}}
                </div>
                {{dFormatDate version.created_at format="medium"}}
              </td>
              <td class="d-table__cell --detail query-history__runs">
                <div class="d-table__mobile-label">
                  {{i18n "explorer.history.runs"}}
                </div>
                {{version.run_count}}
              </td>
              <td class="d-table__cell --controls">
                <div class="d-table__cell-actions">
                  <DButton
                    aria-expanded={{if
                      (this.isExpanded version)
                      "true"
                      "false"
                    }}
                    class="btn-default btn-small query-history__toggle"
                    @action={{fn this.toggle version}}
                    @icon="code"
                    @label={{if
                      (this.isExpanded version)
                      "explorer.history.hide_sql"
                      "explorer.history.view_sql"
                    }}
                  />
                  <DButton
                    class="btn-default btn-small query-history__restore"
                    @action={{fn this.restore version}}
                    @disabled={{eq index 0}}
                    @icon="arrow-rotate-left"
                    @label="explorer.history.restore"
                  />
                </div>
              </td>
            </tr>
            {{#if (this.isExpanded version)}}
              <tr class="d-table__row query-history__detail">
                <td class="d-table__cell" colspan="5">
                  <div class="query-history__name">{{version.name}}</div>
                  {{#if version.description}}
                    <div class="query-history__description">
                      {{version.description}}
                    </div>
                  {{/if}}
                  <div class="query-history__sql">
                    <DHighlightedCode @code={{version.sql}} @lang="sql" />
                  </div>
                </td>
              </tr>
            {{/if}}
          {{/each}}
        </tbody>
      </table>
    {{else}}
      <DEmptyState
        @identifier="query-history"
        @title={{i18n "explorer.history.empty_title"}}
      />
    {{/if}}
  </template>
}
