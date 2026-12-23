import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import DButton from "discourse/ui-kit/d-button";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import { i18n } from "discourse-i18n";

const ALL_GROUPS = "all";

export default class AdminConfigAreasEmojisList extends Component {
  @service adminEmojis;
  @service siteSettings;

  isEmojiSelected = (name) => {
    return this.adminEmojis.selectedEmojis.has(name);
  };

  allVisibleSelected = (emojis) => {
    return (
      emojis.length > 0 &&
      emojis.every((emoji) =>
        this.adminEmojis.selectedEmojis.has(emoji.get("name"))
      )
    );
  };

  someVisibleSelected = (emojis) => {
    return (
      !this.allVisibleSelected(emojis) &&
      emojis.some((emoji) =>
        this.adminEmojis.selectedEmojis.has(emoji.get("name"))
      )
    );
  };

  get newRoute() {
    return adminPageRoute("adminEmojis.new", [], this.siteSettings).route;
  }

  get emojis() {
    return this.adminEmojis.emojis;
  }

  get searchableProps() {
    return ["name"];
  }

  get groupFilterOptions() {
    return [
      {
        value: ALL_GROUPS,
        label: i18n("admin.emoji.all_groups"),
      },
      ...this.adminEmojis.emojiGroups.map((group) => ({
        value: group,
        label: group,
        filterFn: (emoji) => emoji.group === group,
      })),
    ];
  }

  <template>
    {{#if this.emojis}}
      <DFilterControls
        @array={{this.emojis}}
        @dropdownOptions={{this.groupFilterOptions}}
        @dropdownVariant="typeahead"
        @inputPlaceholder={{i18n "admin.emoji.filter_placeholder"}}
        @noResultsMessage={{i18n "admin.emoji.no_results"}}
        @searchableProps={{this.searchableProps}}
      >
        <:actions>
          {{#if this.adminEmojis.isSelecting}}
            <DButton
              class="btn-primary admin-emoji-list__export-btn"
              @action={{this.adminEmojis.exportSelected}}
              @disabled={{this.adminEmojis.exportDisabled}}
              @icon="download"
              @isLoading={{this.adminEmojis.isExporting}}
              @translatedLabel={{this.adminEmojis.exportLabel}}
            />
            <DButton
              class="btn-default admin-emoji-list__cancel-btn"
              @action={{this.adminEmojis.cancelSelecting}}
              @label="cancel"
            />
          {{else}}
            <DButton
              class="btn-default admin-emoji-list__select-to-export"
              @action={{this.adminEmojis.startSelecting}}
              @icon="download"
              @label="admin.emoji.select_to_export"
            />
          {{/if}}
        </:actions>

        <:content as |filteredEmojis|>
          <table class="d-table admin-emoji-list" id="custom_emoji">
            <thead class="d-table__header">
              <tr class="d-table__row">
                {{#if this.adminEmojis.isSelecting}}
                  <th class="d-table__header-cell admin-emoji-list__select-col">
                    <input
                      aria-label={{i18n "admin.emoji.select_all"}}
                      checked={{this.allVisibleSelected filteredEmojis}}
                      class="admin-emoji-list__select-all"
                      indeterminate={{this.someVisibleSelected filteredEmojis}}
                      type="checkbox"
                      {{on
                        "change"
                        (fn this.adminEmojis.toggleAllVisible filteredEmojis)
                      }}
                    />
                  </th>
                {{/if}}
                <th class="d-table__header-cell">{{i18n
                    "admin.emoji.image"
                  }}</th>
                <th class="d-table__header-cell">{{i18n
                    "admin.emoji.name"
                  }}</th>
                <th class="d-table__header-cell">{{i18n
                    "admin.emoji.group"
                  }}</th>
                <th class="d-table__header-cell" colspan="3">{{i18n
                    "admin.emoji.created_by"
                  }}</th>
              </tr>
            </thead>
            <tbody class="d-table__body">
              {{#each filteredEmojis as |emoji|}}
                <tr class="d-table__row">
                  {{#if this.adminEmojis.isSelecting}}
                    <td class="d-table__cell admin-emoji-list__select-col">
                      <input
                        aria-label={{i18n "admin.emoji.select" name=emoji.name}}
                        checked={{this.isEmojiSelected emoji.name}}
                        class="admin-emoji-list__select"
                        type="checkbox"
                        {{on
                          "change"
                          (fn this.adminEmojis.toggleEmojiSelected emoji)
                        }}
                      />
                    </td>
                  {{/if}}
                  <td class="d-table__cell --overview">
                    <img
                      alt={{i18n "admin.emoji.alt"}}
                      class="emoji emoji-custom"
                      src={{emoji.url}}
                      title={{emoji.name}}
                    />
                  </td>
                  <td class="d-table__cell --detail">
                    <div class="d-table__mobile-label">
                      {{i18n "admin.emoji.name"}}
                    </div>
                    :{{emoji.name}}:
                  </td>
                  <td class="d-table__cell --detail">
                    <div class="d-table__mobile-label">
                      {{i18n "admin.emoji.group"}}
                    </div>
                    {{emoji.group}}
                  </td>
                  <td class="d-table__cell --detail">
                    <div class="d-table__mobile-label">
                      {{i18n "admin.emoji.created_by"}}
                    </div>
                    {{emoji.created_by}}
                  </td>
                  {{#unless this.adminEmojis.isSelecting}}
                    <td class="d-table__cell --controls action">
                      <DButton
                        class="btn-default btn-small d-table__cell-action-delete"
                        @action={{fn this.adminEmojis.destroyEmoji emoji}}
                        @label="admin.emoji.delete"
                      />
                    </td>
                  {{/unless}}
                </tr>
              {{/each}}
            </tbody>
          </table>
        </:content>
      </DFilterControls>
    {{else}}
      <AdminConfigAreaEmptyList
        @ctaClass="admin-emoji__add-emoji"
        @ctaLabel="admin.emoji.add"
        @ctaRoute={{this.newRoute}}
        @emptyLabel="admin.emoji.no_emoji"
      />
    {{/if}}
  </template>
}
