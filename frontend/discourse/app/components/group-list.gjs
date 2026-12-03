import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import GroupCard from "discourse/components/group-card";
import PluginOutlet from "discourse/components/plugin-outlet";
import bodyClass from "discourse/helpers/body-class";
import hideApplicationFooter from "discourse/helpers/hide-application-footer";
import withEventValue from "discourse/helpers/with-event-value";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class GroupList extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  get types() {
    const types = [];
    const typeFilters = this.args.groups.extras.type_filters;

    if (typeFilters) {
      typeFilters.forEach((type) =>
        types.push({ id: type, name: i18n(`groups.index.${type}_groups`) })
      );
    }

    return types;
  }

  @action
  new() {
    this.router.transitionTo("groups.new");
  }

  @action
  loadMore() {
    this.args.groups?.loadMore();
  }

  <template>
    {{#if (or @groups.loadingMore @groups.canLoadMore)}}
      {{hideApplicationFooter}}
    {{/if}}

    {{bodyClass "groups-page"}}

    <PluginOutlet
      @connectorTagName="div"
      @name="before-groups-index-container"
    />

    <section class="container groups-index">
      <div class="groups-header">
        {{#if this.currentUser.can_create_group}}
          <DButton
            class="btn-default groups-header-new pull-right"
            @action={{this.new}}
            @icon="plus"
            @label="admin.groups.new.title"
          />
        {{/if}}

        <div class="groups-header-filters">
          <input
            aria-label={{i18n "groups.index.search_results"}}
            class="groups-header-filters-name no-blur"
            placeholder={{i18n "groups.index.all"}}
            type="search"
            value={{@filter}}
            {{on "input" (withEventValue @onFilterChanged)}}
          />

          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              class="groups-header-filters-type"
              @clearMode="button"
              @onChange={{@onTypeChanged}}
              @options={{this.types}}
              @texts={{hash
                ariaLabel=(i18n "groups.index.group_type")
                placeholder=(i18n "groups.index.filter")
              }}
              @value={{@type}}
              @variant="static"
            />
          {{else}}
            <ComboBox
              class="groups-header-filters-type"
              @content={{this.types}}
              @onChange={{@onTypeChanged}}
              @options={{hash clearable=true none="groups.index.filter"}}
              @value={{@type}}
            />
          {{/if}}
        </div>
      </div>

      {{#if @groups.content}}
        <DLoadMore @action={{this.loadMore}}>
          <div class="container">
            <div class="groups-boxes">
              {{#each @groups.content as |group|}}
                <GroupCard @group={{group}} />
              {{/each}}
              <PluginOutlet
                @connectorTagName="div"
                @name="groups-boxes-additional-cards"
              />
            </div>
          </div>
        </DLoadMore>
        <DConditionalLoadingSpinner @condition={{@groups.loadingMore}} />
      {{else}}
        <p role="status">{{i18n "groups.index.empty"}}</p>
      {{/if}}
    </section>
  </template>
}
