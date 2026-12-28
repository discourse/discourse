import { concat } from "@ember/helper";
import SectionRetry from "discourse/admin/components/dashboard/section-retry";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const TWO_COLUMNS = Array.from({ length: 2 });
const THREE_COLUMNS = Array.from({ length: 3 });
const DEFAULT_HIGHLIGHTS = ["new_signups", "dau_mau", "new_contributors"];
const REPORT_CARDS = Array.from({ length: 4 });
const LIST_ROWS = Array.from({ length: 5 });

export default <template>
  <div
    aria-label={{unless
      @retry
      (i18n "admin.dashboard.loading_section" section=@title)
    }}
    class={{dConcatClass
      "db-skeleton"
      (if @retry "--error")
      (if (or (not @retry) @loading) "--animation")
    }}
    role={{unless @retry "status"}}
    ...attributes
  >
    <section class="db-skeleton__section">
      {{#if (and @id (not @bodyOnly))}}
        <div class="db-section__header-row">
          <h2 class="db-section__header">{{@title}}</h2>
          {{#if (and (eq @id "reports") @isAdmin)}}
            <div class="db-skeleton__manage"></div>
          {{/if}}
        </div>
        {{#if (eq @id "reports")}}
          <p class="db-section__intro">{{i18n
              "admin.dashboard.reports_section.description"
            }}</p>
        {{/if}}
      {{/if}}
      <div class="db-skeleton__body">
        <div
          aria-hidden="true"
          class={{dConcatClass
            "db-skeleton__placeholder"
            (if @id (concat "db-skeleton__" @id))
          }}
        >
          {{#if (eq @id "system")}}
            <div class="db-section__wrapper --row --system">
              {{#each THREE_COLUMNS}}
                <div class="db-section__row-block db-system__block">
                  <div class="db-skeleton__row-block-title"></div>
                  <div class="db-skeleton__kpi-value"></div>
                  <div class="db-skeleton__kpi-label"></div>
                  <div class="db-skeleton__kpi-delta"></div>
                </div>
              {{/each}}
            </div>
          {{else if (eq @id "highlights")}}
            <div class="db-section__wrapper --row --highlights">
              {{#each (or @layout.highlights DEFAULT_HIGHLIGHTS) as |type|}}
                <div class="db-section__row-block db-skeleton__kpi">
                  <div class="db-kpi__value db-skeleton__kpi-value"></div>
                  {{#if @retry}}
                    <div class="db-skeleton__kpi-label"></div>
                  {{else}}
                    <div class="db-kpi__label">{{i18n
                        (concat "admin.dashboard.highlights.kpi." type ".label")
                      }}
                      {{dIcon "far-circle-question"}}</div>
                  {{/if}}
                  <div class="db-delta db-skeleton__kpi-delta"></div>
                </div>
              {{/each}}
            </div>
          {{else if (eq @id "reports")}}
            <div class="db-section__wrapper --grid --no-border">
              {{#each
                (if (eq @layout.reports undefined) REPORT_CARDS @layout.reports)
                as |card|
              }}
                <div
                  class={{dConcatClass
                    "db-skeleton__report-card db-report__card"
                    (if (gt card.cols 1) "--wide")
                    (if (gt card.rows 1) (concat "--rows-" card.rows))
                  }}
                >
                  <div class="db-skeleton__report-card-header">
                    <div class="db-skeleton__report-card-title"></div>
                    <div class="db-skeleton__report-card-label"></div>
                  </div>
                  <div class="db-skeleton__report-card-chart"></div>
                </div>
              {{/each}}
              {{#if (and @isAdmin (lt @layout.reports.length 10))}}
                <div class="db-skeleton__add-report"></div>
              {{/if}}
            </div>
          {{else if (and (eq @id "search") (not @logSearchQueries))}}
            <div class="db-section__wrapper --column">
              <p class="db-section__callout">
                <span class="db-skeleton__text-line"></span>
              </p>
            </div>
          {{else if
            (or (eq @id "search") (eq @id "traffic") (eq @id "engagement"))
          }}
            <div class="db-skeleton__section-wrapper">
              <div class="db-skeleton__subheader">
                <div class="db-skeleton__subintro">
                  <div class="db-skeleton__heading-line"></div>
                  <div class="db-skeleton__text-line"></div>
                  <div class="db-skeleton__text-line --short"></div>
                </div>
                <div class="db-skeleton__metric-row">
                  {{#each (if (eq @id "search") TWO_COLUMNS THREE_COLUMNS)}}
                    <div class="db-skeleton__metric">
                      <div class="db-skeleton__metric-number"></div>
                      <div class="db-skeleton__metric-label"></div>
                    </div>
                  {{/each}}
                </div>
              </div>
              {{#if (eq @id "traffic")}}
                <div class="db-skeleton__chart"></div>
                <div class="db-section__footer">
                  <div class="db-skeleton__metric-label"></div>
                  <div class="db-skeleton__metric-label"></div>
                </div>
              {{/if}}
              {{#if (or (not (eq @id "traffic")) @showTrafficCards)}}
                <div class="db-skeleton__row">
                  {{#each (if (eq @id "traffic") THREE_COLUMNS TWO_COLUMNS)}}
                    <div class="db-skeleton__row-block">
                      <div class="db-skeleton__row-block-title"></div>
                      <ul aria-hidden="true" class="db-skeleton__list">
                        {{#each LIST_ROWS}}
                          <li class="db-skeleton__list-row">
                            <span class="db-skeleton__list-name"></span>
                            <span class="db-skeleton__list-value"></span>
                          </li>
                        {{/each}}
                      </ul>
                    </div>
                  {{/each}}
                </div>
              {{/if}}
            </div>
          {{else}}
            <div class="db-skeleton__section-wrapper">
              {{#each LIST_ROWS}}
                <div class="db-skeleton__text-line"></div>
              {{/each}}
            </div>
          {{/if}}
        </div>
        {{#if @retry}}
          <SectionRetry
            @loading={{@loading}}
            @message={{@message}}
            @retry={{@retry}}
            @retryLabel={{@retryLabel}}
            @section={{@title}}
          />
        {{/if}}
      </div>
    </section>
  </div>
</template>
