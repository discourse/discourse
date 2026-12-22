import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import TagGroupsForm from "discourse/components/tag-groups-form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Spike: Spaces › Discussion › Tags edits tag groups in the tab, as today's
// /tag_groups page does: the list (or what tag groups are for, before the
// first one), and the picked group's form; New group is the page's action.
export default class AdminFeatureTagGroups extends Component {
  @service siteSettings;
  @service store;

  @tracked tagGroups = null;
  @tracked selected = null;

  select = (tagGroup) => {
    tagGroup.set("savingStatus", null);
    this.selected = tagGroup;
  };

  create = () => {
    this.selected = this.store.createRecord("tagGroup", {
      name: i18n("tagging.groups.new_name"),
    });
  };

  saved = () => {
    this.tagGroups = [...this.tagGroups, this.selected];
    this.selected = null;
  };

  destroyed = () => {
    const tagGroups = [...this.tagGroups];
    removeValueFromArray(tagGroups, this.selected);
    this.tagGroups = tagGroups;
    this.selected = null;
  };

  constructor() {
    super(...arguments);
    this.load();
  }

  get isNew() {
    return this.selected?.isNew;
  }

  async load() {
    try {
      this.tagGroups = (await this.store.findAll("tagGroup")).content;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    {{#if this.siteSettings.tagging_enabled}}
      <DPageSubheader>
        <:actions as |actions|>
          <actions.Primary
            class="admin-feature-tag-groups__new"
            @action={{this.create}}
            @icon="plus"
            @label="admin.new_navigation.actions.add_tag_group"
          />
        </:actions>
      </DPageSubheader>
    {{/if}}
    <div class="admin-feature-tag-groups">
      {{#if this.siteSettings.tagging_enabled}}
        <DConditionalLoadingSpinner @condition={{eq this.tagGroups null}}>
          <div class="tag-groups-container">
            {{#if this.tagGroups.length}}
              <div class="tag-groups-sidebar content-list">
                <ul>
                  {{#each this.tagGroups as |tagGroup|}}
                    <li>
                      <DButton
                        class="btn-transparent admin-feature-tag-groups__group
                          {{if (eq tagGroup this.selected) '--active'}}"
                        @action={{fn this.select tagGroup}}
                        @translatedLabel={{tagGroup.name}}
                      />
                    </li>
                  {{/each}}
                </ul>
              </div>
            {{else if (not this.selected)}}
              <DEmptyState
                class="admin-feature-tag-groups__empty"
                @body={{i18n "tagging.groups.about_description"}}
                @icon="tags"
                @identifier="admin-tag-groups-empty"
                @title={{i18n "tagging.groups.about_heading_empty"}}
              />
            {{/if}}

            {{#if this.selected}}
              <div class="tag-group-content">
                <h3>
                  {{if
                    this.isNew
                    (i18n "tagging.groups.new_title")
                    (i18n "tagging.groups.edit_title")
                  }}
                </h3>
                {{#each (array this.selected) key="@identity" as |tagGroup|}}
                  <TagGroupsForm
                    @model={{tagGroup}}
                    @onDestroy={{this.destroyed}}
                    @onSave={{if this.isNew this.saved}}
                  />
                {{/each}}
              </div>
            {{/if}}
          </div>
        </DConditionalLoadingSpinner>
      {{else}}
        <div class="alert info">{{i18n "tagging.groups.disabled"}}</div>
      {{/if}}
    </div>
  </template>
}
