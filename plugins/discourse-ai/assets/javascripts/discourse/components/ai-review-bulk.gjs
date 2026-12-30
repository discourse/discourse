import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { concat, uniqueId } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { underscore } from "@ember/string";
import { actionModalClassMap } from "discourse/components/reviewable/item";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import AiReviewAssessment, {
  assessmentScores,
  suggestedActionLabel,
} from "./ai-review-assessment.gjs";
import AiReviewRescanBanner from "./ai-review-rescan-banner.gjs";

const PENDING = "pending";
const APPLYING = "applying";
const APPLIED = "applied";
const FAILED = "failed";
const HANDLED = "handled";
const BLOCKING_ACTIONS = new Set([
  "delete_user_block",
  "delete_and_block_user",
]);
const userList = (rows) =>
  [...new Set(rows.map((r) => r.suggestion.username).filter(Boolean))].join(
    ", "
  );

const BulkConfirmBody = <template>
  <div class="ai-review-bulk-confirm">
    <p>{{@model.summary}}</p>
    <ul>
      {{#each @model.groups as |g|}}
        <li class={{if g.destructive "--destructive"}}>
          <strong>{{g.label}} ({{g.count}})</strong>{{#if g.users}}
            —
            {{g.users}}{{/if}}
        </li>
      {{/each}}
    </ul>
    {{#if @model.liftsSilence}}<p>{{@model.liftsSilence}}</p>{{/if}}
    {{#if @model.blocksEmailIp}}<p
        class="--destructive"
      >{{@model.blocksEmailIp}}</p>{{/if}}
  </div>
</template>;

class Row {
  @tracked error;
  @tracked selected = false;
  @tracked status;

  constructor(suggestion, states) {
    this.suggestion = suggestion;
    this.action = suggestion.action;
    this.blockedReason =
      suggestion.blocked_reason ||
      (actionModalClassMap[this.action?.server_action] && "needs_input");
    this.key = `${suggestion.id}:${suggestion.version}:${suggestion.suggestion_id}`;
    const saved = states.get(this.key);
    this.status = saved?.status ?? PENDING;
    this.error = saved?.error;
  }

  get actionLabel() {
    if (this.action) {
      return suggestedActionLabel(
        this.suggestion.assessment,
        this.action.label
      );
    }
  }

  get actionLinksToReview() {
    return (
      this.status === PENDING &&
      this.blockedReason === "needs_input" &&
      Boolean(this.actionLabel)
    );
  }

  get selectable() {
    return (
      this.action &&
      Number.isInteger(this.suggestion.suggestion_id) &&
      !this.blockedReason &&
      (this.status === PENDING || this.status === FAILED)
    );
  }

  get checked() {
    return this.selectable && this.selected;
  }

  get typeLabel() {
    return i18n(`review.types.${underscore(this.suggestion.type)}.title`, {
      defaultValue: this.suggestion.type,
    });
  }

  get reasons() {
    return (this.suggestion.reasons || []).join(", ");
  }

  get statusLabel() {
    if (this.status === FAILED) {
      return this.error;
    }
    if (this.status !== PENDING) {
      return i18n(`discourse_ai.review_bulk.status.${this.status}`);
    }
    if (this.blockedReason && !this.actionLinksToReview) {
      return i18n(`discourse_ai.review_bulk.blocked.${this.blockedReason}`);
    }
  }

  matchesSelection(previous) {
    return (
      this.selectable &&
      previous?.checked &&
      this.action.server_action === previous.action.server_action &&
      this.action.destructive === previous.action.destructive &&
      this.suggestion.assessment.action_name ===
        previous.suggestion.assessment.action_name &&
      this.suggestion.assessment.outcome ===
        previous.suggestion.assessment.outcome &&
      this.suggestion.assessment.lifts_silence ===
        previous.suggestion.assessment.lifts_silence
    );
  }
}

export default class AiReviewBulk extends Component {
  @service currentUser;
  @service dialog;
  @service router;

  @tracked applying = false;
  @tracked refreshing = false;
  @tracked rescanRefreshKey = 0;

  #confirming = false;
  #refreshPending = false;
  #rowStates = new Map();

  @cached
  get rows() {
    return this.args.suggestions.map((item) => new Row(item, this.#rowStates));
  }

  get selectableRows() {
    return this.rows.filter((row) => row.selectable);
  }

  get selectedRows() {
    return this.rows.filter((row) => row.checked);
  }

  get allSelected() {
    return (
      this.selectableRows.length > 0 &&
      this.selectedRows.length === this.selectableRows.length
    );
  }

  get conflictingUsers() {
    const targets = new Set(
      this.destructiveRows.map((row) => row.suggestion.username)
    );
    return userList(
      this.selectedRows.filter(
        (row) => !row.action.destructive && targets.has(row.suggestion.username)
      )
    );
  }

  get destructiveRows() {
    return this.selectedRows.filter((row) => row.action.destructive);
  }

  get applyDisabled() {
    return (
      this.applying ||
      this.refreshing ||
      this.selectedRows.length === 0 ||
      Boolean(this.conflictingUsers)
    );
  }

  @action
  toggleEligibleOnly() {
    this.args.onFilter({ eligible_only: !this.args.eligibleOnly });
  }

  @action
  toggleAll(event) {
    const { checked } = event.target;
    this.selectableRows.forEach((row) => (row.selected = checked));
  }

  @action
  toggle(row, event) {
    row.selected = event.target.checked;
  }

  @action
  async confirmApply() {
    if (this.applyDisabled) {
      return;
    }

    const rows = this.selectedRows;
    const destructive = this.destructiveRows.length;
    const grouped = new Map();
    for (const row of rows) {
      const key = `${row.action.server_action}:${row.action.label}`;
      if (!grouped.has(key)) {
        grouped.set(key, []);
      }
      grouped.get(key).push(row);
    }

    const p = "discourse_ai.review_bulk";
    const silence = userList(
      rows.filter((r) => r.suggestion.assessment?.lifts_silence)
    );
    const blocked = userList(
      rows.filter((r) => BLOCKING_ACTIONS.has(r.action.server_action))
    );
    const groups = [...grouped.values()]
      .map((group) => ({
        ...group[0].action,
        count: group.length,
        users: userList(group),
      }))
      .sort((a, b) => Number(b.destructive) - Number(a.destructive));
    const key = destructive > 0 ? "confirm_destructive" : "confirm";

    this.#confirming = true;
    const confirmed = await this.dialog[
      destructive > 0 ? "deleteConfirm" : "confirm"
    ]({
      bodyComponent: BulkConfirmBody,
      bodyComponentModel: {
        summary: i18n(`${p}.${key}`, { count: rows.length, destructive }),
        groups,
        liftsSilence:
          silence && i18n(`${p}.confirm_lifts_silence`, { users: silence }),
        blocksEmailIp:
          blocked && i18n(`${p}.confirm_blocks_email_ip`, { users: blocked }),
      },
    });
    this.#confirming = false;
    if (this.isDestroying) {
      return;
    }
    if (confirmed) {
      await this.#apply(rows);
    }
    if (this.isDestroying) {
      return;
    }
    if (this.#refreshPending) {
      this.#refreshPending = false;
      await this.rescanComplete();
    } else if (confirmed) {
      this.args.onApplied?.();
    }
  }

  @action
  refresh() {
    this.rescanRefreshKey++;
    this.#rowStates.clear();
    this.router.refresh("review.bulk");
  }

  @action
  async rescanComplete() {
    if (this.applying || this.#confirming) {
      this.#refreshPending = true;
      return;
    }
    const url = this.router.currentURL;
    const previous = new Map(this.rows.map((row) => [row.key, row]));
    this.refreshing = true;
    try {
      await this.router.refresh("review.bulk");
      if (!this.isDestroying && this.router.currentURL === url) {
        for (const row of this.rows) {
          if (row.matchesSelection(previous.get(row.key))) {
            row.selected = true;
          }
        }
      }
    } catch (error) {
      if (error.name !== "TransitionAborted") {
        popupAjaxError(error);
      }
    } finally {
      this.refreshing = false;
    }
  }

  async #apply(rows) {
    this.applying = true;

    try {
      for (const row of rows) {
        if (this.isDestroying || !this.rows.includes(row)) {
          return;
        }
        // An earlier action in this run can resolve later items too.
        if (row.selectable) {
          await this.#applyRow(row);
        }
      }
    } finally {
      this.applying = false;
    }
  }

  async #applyRow(row) {
    const { id, version, action: suggested } = row.suggestion;
    row.status = APPLYING;

    try {
      const { reviewable_perform_result: result } = await ajax(
        `/review/${id}/perform/${suggested.server_action}?version=${version}`,
        {
          type: "PUT",
          data: {
            ai_suggestion_id: row.suggestion.suggestion_id,
            ai_lifts_silence: row.suggestion.assessment.lifts_silence,
          },
        }
      );
      this.#setResult(row, APPLIED);
      this.#markHandled(result);

      if (result.reviewable_count !== undefined) {
        this.currentUser.updateReviewableCount(result.reviewable_count);
      }
    } catch (error) {
      this.#setResult(row, FAILED, extractError(error));
    }
  }

  #markHandled(result) {
    const ids = new Set([
      ...(result.remove_reviewable_ids || []),
      ...Object.keys(result.reviewable_updates || {}).map(Number),
    ]);

    for (const row of this.rows) {
      if (row.status !== APPLIED && ids.has(row.suggestion.id)) {
        this.#setResult(row, HANDLED);
      }
    }
  }

  #setResult(row, status, error) {
    row.status = status;
    row.error = error;
    if (status !== FAILED) {
      row.selected = false;
    }
    this.#rowStates.set(row.key, { status, error });
  }

  <template>
    {{yield (hash refresh=this.refresh applying=this.applying)}}
    <div class="ai-review-bulk">
      {{#if (and this.currentUser.admin @canRescan)}}
        <AiReviewRescanBanner
          @disabled={{this.applying}}
          @onComplete={{this.rescanComplete}}
          @refreshKey={{this.rescanRefreshKey}}
        />
      {{/if}}
      <div class="ai-review-bulk__header">
        <div class="ai-review-bulk__selection">
          <label class="checkbox-label ai-review-bulk__select-all-label">
            <input
              checked={{this.allSelected}}
              class="ai-review-bulk__select-all"
              disabled={{or this.applying (not this.selectableRows.length)}}
              type="checkbox"
              {{on "change" this.toggleAll}}
            />
            {{i18n "discourse_ai.review_bulk.select_all"}}
          </label>
          <div class="ai-review-bulk__eligibility">
            {{#let (uniqueId) as |toggleId|}}
              <DToggleSwitch
                class="ai-review-bulk__eligible-only"
                disabled={{this.applying}}
                id={{toggleId}}
                @state={{@eligibleOnly}}
                {{on "click" this.toggleEligibleOnly}}
              />
              <label
                class="checkbox-label ai-review-bulk__eligible-label"
                for={{toggleId}}
              >
                {{i18n "discourse_ai.review_bulk.eligible_only"}}
              </label>
            {{/let}}
          </div>
        </div>
        <DButton
          class="btn-primary ai-review-bulk__apply"
          @action={{this.confirmApply}}
          @disabled={{this.applyDisabled}}
          @icon="discourse-sparkles"
          @isLoading={{this.applying}}
          @translatedLabel={{if
            this.selectedRows.length
            (i18n
              "discourse_ai.review_bulk.apply" count=this.selectedRows.length
            )
            (i18n "discourse_ai.review_bulk.apply_selected")
          }}
        />
      </div>

      {{#if this.rows.length}}
        {{#if this.conflictingUsers}}
          <div class="alert alert-error ai-review-bulk__conflict" role="alert">
            {{i18n
              "discourse_ai.review_bulk.user_conflict"
              users=this.conflictingUsers
            }}
          </div>
        {{/if}}

        <table class="d-table ai-review-bulk__table">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th
                class="d-table__header-cell ai-review-bulk__select"
                scope="col"
              >
                <span class="sr-only">{{i18n
                    "discourse_ai.review_bulk.select_all"
                  }}</span>
              </th>
              <th class="d-table__header-cell ai-review-bulk__item" scope="col">
                {{i18n "discourse_ai.review_bulk.columns.item"}}
              </th>
              <th
                class="d-table__header-cell ai-review-bulk__assessment"
                scope="col"
              >
                {{i18n "discourse_ai.review_bulk.columns.assessment"}}
              </th>
              <th
                class="d-table__header-cell ai-review-bulk__confidence"
                scope="col"
              >
                {{i18n "discourse_ai.review_assessment.confidence"}}
              </th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each this.rows as |row|}}
              <tr
                class={{dConcatClass
                  "d-table__row"
                  "ai-review-bulk__row"
                  (concat "--" row.status)
                }}
                data-reviewable-id={{row.suggestion.id}}
              >
                <td class="d-table__cell ai-review-bulk__select">
                  <input
                    aria-label={{i18n
                      "discourse_ai.review_bulk.select_item"
                      id=row.suggestion.id
                    }}
                    checked={{row.checked}}
                    class="ai-review-bulk__checkbox"
                    disabled={{or this.applying (not row.selectable)}}
                    type="checkbox"
                    {{on "change" (fn this.toggle row)}}
                  />
                </td>
                <td class="d-table__cell ai-review-bulk__item">
                  <div class="ai-review-bulk__title">
                    <LinkTo
                      title={{i18n
                        "discourse_ai.review_bulk.open_item"
                        id=row.suggestion.id
                      }}
                      @model={{row.suggestion.id}}
                      @route="review.show"
                    >{{or row.suggestion.title row.typeLabel}}</LinkTo>
                  </div>
                  <div class="ai-review-bulk__meta">
                    {{#if row.suggestion.username}}
                      <span
                        class="ai-review-bulk__user"
                      >{{row.suggestion.username}}</span>
                    {{/if}}
                    {{#if row.reasons}}
                      <span
                        class="ai-review-bulk__reason"
                      >{{row.reasons}}</span>
                    {{/if}}
                    <span class="ai-review-bulk__created">{{dAgeWithTooltip
                        row.suggestion.created_at
                      }}</span>
                  </div>
                  {{#if row.suggestion.excerpt}}
                    <div
                      class="ai-review-bulk__excerpt"
                      title={{row.suggestion.excerpt}}
                    >{{row.suggestion.excerpt}}</div>
                  {{/if}}
                </td>
                <td class="d-table__cell ai-review-bulk__assessment">
                  <AiReviewAssessment
                    @assessment={{row.suggestion.assessment}}
                    @inlineDetails={{true}}
                  />
                  {{#if row.actionLabel}}
                    <div
                      class={{dConcatClass
                        "ai-review-bulk__action-label"
                        (if row.action.destructive "--destructive")
                      }}
                    >
                      {{#if row.actionLinksToReview}}
                        <LinkTo
                          class="ai-review-bulk__open"
                          @model={{row.suggestion.id}}
                          @route="review.show"
                        >{{row.actionLabel}}
                          {{dIcon "up-right-from-square"}}</LinkTo>
                      {{else}}
                        {{row.actionLabel}}
                      {{/if}}
                    </div>
                  {{/if}}
                  <span aria-live="polite" class="ai-review-bulk__status">
                    {{#if row.statusLabel}}
                      {{#if (eq row.status "pending")}}
                        <LinkTo
                          aria-label={{row.statusLabel}}
                          class="ai-review-bulk__open"
                          @model={{row.suggestion.id}}
                          @route="review.show"
                        >{{row.statusLabel}}
                          {{dIcon "up-right-from-square"}}</LinkTo>
                      {{else}}
                        {{row.statusLabel}}
                      {{/if}}
                    {{/if}}
                  </span>
                </td>
                <td class="d-table__cell ai-review-bulk__confidence">
                  {{#let
                    (assessmentScores row.suggestion.assessment row.actionLabel)
                    as |scores|
                  }}
                    {{#if scores.length}}
                      <dl class="ai-review-bulk__scores">
                        {{#each scores as |score|}}
                          <div class="ai-review-bulk__score">
                            <dt>{{score.label}}</dt>
                            <dd>{{score.percent}}</dd>
                          </div>
                        {{/each}}
                      </dl>
                    {{/if}}
                  {{/let}}
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      {{else}}
        <div class="no-review ai-review-bulk__empty">
          {{dIcon "discourse-sparkles"}}
          {{#if @eligibleOnly}}
            {{i18n "discourse_ai.review_bulk.none_eligible"}}
          {{else}}
            {{i18n "discourse_ai.review_bulk.none"}}
          {{/if}}
        </div>
      {{/if}}
    </div>
  </template>
}
