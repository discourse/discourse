import Component from "@glimmer/component";
import { trustHTML } from "@ember/template";
import DashboardSection from "discourse/admin/components/dashboard/section";
import { featureUrl } from "discourse/admin/lib/admin-ia-destination";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { findFeatureIn } from "discourse/lib/admin-ia-sections";
import getUrl from "discourse/lib/get-url";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import I18n, { i18n } from "discourse-i18n";

const PREFIX = "admin.dashboard.sections.system";

function urlFor(itemId, fallback) {
  const feature = findFeatureIn(adminIaSections(), itemId);
  return getUrl(feature ? featureUrl(feature.item) : fallback);
}

export default class DashboardSystem extends Component {
  // Updates owns the version and What's new.
  get updatesUrl() {
    return urlFor("updates", "/admin/whats-new");
  }

  // Backups' Overview owns the details of the backup store (OV-2).
  get backupsUrl() {
    return urlFor("backups", "/admin/backups");
  }

  get backups() {
    return this.args.data?.storage?.backups;
  }

  get uploads() {
    return this.args.data?.storage?.uploads;
  }

  get #storeEntries() {
    return [
      { key: "backups", stats: this.backups, className: "" },
      { key: "uploads", stats: this.uploads, className: "--alt" },
    ].filter((entry) => entry.stats);
  }

  // Only a local store is bounded, so only local stores can be charted against
  // free space. An external store has no ceiling to report at all.
  get #localEntries() {
    return this.#storeEntries.filter((entry) => !entry.stats.remote);
  }

  get #usedBytes() {
    return this.#localEntries.reduce(
      (sum, entry) => sum + (entry.stats.used_bytes ?? 0),
      0
    );
  }

  get #freeBytes() {
    return (
      this.#localEntries.find((entry) => entry.stats.free_bytes != null)?.stats
        .free_bytes ?? null
    );
  }

  get usedSpace() {
    return I18n.toHumanSize(this.#usedBytes);
  }

  get freeSpace() {
    const free = this.#freeBytes;
    return free == null ? null : I18n.toHumanSize(free);
  }

  // Segments plus the remaining free space add up to the whole track, so the
  // denominator is the local disk rather than the total across every store.
  get barSegments() {
    const free = this.#freeBytes;

    if (free == null) {
      return [];
    }

    const local = this.#localEntries.filter((entry) => entry.stats.used_bytes);
    const total = local.reduce((sum, e) => sum + e.stats.used_bytes, 0) + free;

    return local.map((entry) => ({
      key: entry.key,
      className: entry.className,
      title: i18n(`admin.dashboard.${entry.key}`),
      style: trustHTML(
        `width: ${Math.min(100, (entry.stats.used_bytes / total) * 100).toFixed(1)}%`
      ),
    }));
  }

  get barLabel() {
    return i18n("admin.dashboard.space_used_and_free", {
      usedSize: this.usedSpace,
      freeSize: this.freeSpace,
    });
  }

  get backupsSummary() {
    return i18n(`${PREFIX}.backups_size`, {
      count: this.backups.count,
      size: I18n.toHumanSize(this.backups.used_bytes),
    });
  }

  get uploadsSummary() {
    return i18n(`${PREFIX}.uploads_size`, {
      size: I18n.toHumanSize(this.uploads?.used_bytes ?? 0),
    });
  }

  <template>
    <DashboardSection
      ...attributes
      @layout="row"
      @title={{i18n "admin.dashboard.sections.system.title"}}
    >
      {{#if @fetchError}}
        <div class="db-section__error" role="alert">
          {{i18n "admin.dashboard.sections.system.fetch_error"}}
        </div>
      {{else if @data}}
        <div class="db-section__row-block db-system__block --version">
          <div class="db-section__row-block-header">
            <h3 class="db-section__header">
              {{dIcon "tag" class="db-system__block-icon"}}
              {{i18n "admin.dashboard.version"}}
            </h3>
          </div>
          <div class="db-system__footer">
            <a class="db-system__link" href={{this.updatesUrl}}>
              {{i18n "admin.dashboard.sections.system.version_in_updates"}}
            </a>
          </div>
        </div>

        {{#if @data.storage}}
          <div class="db-section__row-block db-system__block --storage">
            <div class="db-section__row-block-header">
              <h3 class="db-section__header">
                {{dIcon "database" class="db-system__block-icon"}}
                {{i18n "admin.dashboard.sections.system.storage"}}
              </h3>
            </div>

            <div class="db-system__headline">
              <div class="db-system__value">
                {{i18n "admin.dashboard.space_used" usedSize=this.usedSpace}}
              </div>
              {{#if this.freeSpace}}
                <div class="db-system__label">
                  {{i18n
                    "admin.dashboard.sections.system.space_free"
                    size=this.freeSpace
                  }}
                </div>
              {{/if}}
            </div>

            <div>
              {{#if this.barSegments}}
                <div
                  aria-label={{this.barLabel}}
                  class="db-bar-track"
                  role="img"
                >
                  {{#each this.barSegments key="key" as |segment|}}
                    <span
                      class={{dConcatClass "db-bar-fill" segment.className}}
                      style={{segment.style}}
                      title={{segment.title}}
                    ></span>
                  {{/each}}
                </div>
              {{/if}}

              <div class="db-system__breakdown">
                {{#if this.backups}}
                  <span class="db-system__breakdown-item">
                    {{this.backupsSummary}}
                  </span>
                  <span class="dot-separator"></span>
                {{/if}}
                <span class="db-system__breakdown-item">
                  {{this.uploadsSummary}}
                </span>
              </div>
            </div>

            {{#if this.backups}}
              <div class="db-system__footer">
                {{#if this.backups.last_backup_taken_at}}
                  <div class="db-system__label">
                    <span>{{trustHTML
                        (i18n
                          "admin.dashboard.sections.system.latest_backup"
                          date=(dFormatDate
                            this.backups.last_backup_taken_at leaveAgo="true"
                          )
                        )
                      }}</span>
                  </div>
                {{/if}}
                <a class="db-system__link" href={{this.backupsUrl}}>
                  {{i18n "admin.dashboard.sections.system.manage_backups"}}
                </a>
              </div>
            {{/if}}
          </div>
        {{/if}}

      {{/if}}
    </DashboardSection>
  </template>
}
