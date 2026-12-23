import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DHighlightedCode from "discourse/ui-kit/d-highlighted-code";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import DPill from "discourse/ui-kit/d-pill";
import DUserLink from "discourse/ui-kit/d-user-link";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import { i18n } from "discourse-i18n";

export default class QueryHistory extends Component {
  @service dialog;

  @tracked restoring = false;
  @tracked selected = null;

  get restoreDisabled() {
    return !this.selected || this.selected.current || this.restoring;
  }

  @action
  async loadVersions() {
    const result = await ajax(
      `/admin/plugins/discourse-data-explorer/queries/${this.args.model.query.id}/versions`
    );
    const versions = result.versions.map((version, index) => ({
      ...version,
      current: index === 0,
    }));

    this.selected = versions[1] ?? versions[0] ?? null;
    return versions.length ? versions : null;
  }

  @action
  restore() {
    const version = this.selected;

    this.dialog.yesNoConfirm({
      message: i18n("explorer.history.restore_confirm", {
        number: version.version_number,
      }),
      didConfirm: async () => {
        this.restoring = true;
        try {
          await this.args.model.restore(version);
          this.args.closeModal();
        } catch (error) {
          popupAjaxError(error);
        } finally {
          this.restoring = false;
        }
      },
    });
  }

  @action
  select(version) {
    this.selected = version;
  }

  <template>
    <DModal
      class="query-history-modal"
      @closeModal={{@closeModal}}
      @title={{i18n "explorer.history.title"}}
    >
      <:body>
        <DAsyncContent @asyncData={{this.loadVersions}}>
          <:content as |versions|>
            <div class="query-history">
              <ul class="query-history__versions">
                {{#each versions as |version|}}
                  <li
                    class={{dConcatClass
                      "query-history__item"
                      (if (eq version this.selected) "is-selected")
                    }}
                  >
                    <DButton
                      aria-pressed={{if
                        (eq version this.selected)
                        "true"
                        "false"
                      }}
                      class="btn-transparent query-history__version"
                      @action={{fn this.select version}}
                    >
                      <span class="query-history__version-title">
                        {{i18n
                          "explorer.history.version"
                          number=version.version_number
                        }}
                        {{#if version.current}}
                          <DPill
                            @label={{i18n "explorer.history.current"}}
                            @type="success"
                          />
                        {{/if}}
                      </span>
                      <span class="query-history__version-meta">
                        {{dFormatDate version.created_at format="medium"}}
                        {{#if version.user}}
                          ·
                          {{version.user.username}}
                        {{/if}}
                      </span>
                    </DButton>
                  </li>
                {{/each}}
              </ul>

              <div class="query-history__preview">
                <div class="query-history__name">{{this.selected.name}}</div>
                {{#if this.selected.description}}
                  <div class="query-history__description">
                    {{this.selected.description}}
                  </div>
                {{/if}}
                {{#if this.selected.user}}
                  <DUserLink
                    class="query-history__author"
                    @user={{this.selected.user}}
                  >
                    {{dAvatar this.selected.user imageSize="tiny"}}
                    <span>{{this.selected.user.username}}</span>
                  </DUserLink>
                {{/if}}
                <div class="query-history__sql">
                  <DHighlightedCode @code={{this.selected.sql}} @lang="sql" />
                </div>
              </div>
            </div>
          </:content>
          <:empty>
            <DEmptyState
              @body={{i18n "explorer.history.empty_body"}}
              @identifier="query-history"
              @title={{i18n "explorer.history.empty_title"}}
            />
          </:empty>
        </DAsyncContent>
      </:body>
      <:footer>
        <DButton
          class="btn-primary query-history__restore"
          @action={{this.restore}}
          @disabled={{this.restoreDisabled}}
          @icon="arrow-rotate-left"
          @isLoading={{this.restoring}}
          @label="explorer.history.restore"
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
