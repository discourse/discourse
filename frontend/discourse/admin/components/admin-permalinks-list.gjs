import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import Permalink from "discourse/admin/models/permalink";
import DMenu from "discourse/float-kit/components/d-menu";
import { removeValueFromArray } from "discourse/lib/array-tools";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import { clipboardCopy } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import dCategoryLink from "discourse/ui-kit/helpers/d-category-link";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const PermalinkEmptyList = <template>
  <AdminConfigAreaEmptyList
    @ctaClass="admin-permalinks__add-permalink"
    @ctaLabel="admin.permalink.add"
    @ctaRoute={{@ctaRoute}}
    @emptyLabel="admin.permalink.no_permalinks"
  />
</template>;

export default class AdminPermalinksList extends Component {
  @service dialog;
  @service siteSettings;
  @service store;
  @service toasts;

  @tracked loading = false;

  /** @type {string | null} */
  @tracked filter = null;
  @autoTrackedArray permalinks = this.args.permalinks;

  hasPermalinks = this.args.permalinks.length > 0;

  get newRoute() {
    return this.#route("adminPermalinks.new");
  }

  get editRoute() {
    return this.#route("adminPermalinks.edit");
  }

  get showEmptyList() {
    return !this.loading && !this.filter && this.permalinks.length === 0;
  }

  @action
  onFilterChange(event) {
    this.filter = event.target.value;
    discourseDebounce(this, this.#loadPermalinks, INPUT_DELAY);
  }

  @action
  onResetFilters() {
    this.filter = null;
    this.#loadPermalinks();
  }

  @action
  copyUrl(pl) {
    let linkElement = document.querySelector(`#admin-permalink-${pl.id}`);
    clipboardCopy(linkElement.textContent);
    this.toasts.success({
      duration: "short",
      data: {
        message: i18n("admin.permalink.copy_success"),
      },
    });
  }

  @action
  destroyRecord(permalink) {
    this.dialog.deleteConfirm({
      title: i18n("admin.permalink.delete_confirm"),
      didConfirm: async () => {
        try {
          await this.store.destroyRecord("permalink", permalink);
          removeValueFromArray(this.permalinks, permalink);
        } catch {
          this.dialog.alert(i18n("generic_error"));
        }
      },
    });
  }

  async #loadPermalinks() {
    this.loading = true;

    try {
      this.permalinks = await Permalink.findAll(this.filter);
    } finally {
      this.loading = false;
    }
  }

  #route(name) {
    return adminPageRoute(name, [], this.siteSettings).route;
  }

  <template>
    {{#if this.hasPermalinks}}
      <DFilterControls
        @array={{this.permalinks}}
        @inputPlaceholder={{i18n "admin.permalink.form.filter"}}
        @loading={{this.loading}}
        @noResultsMessage={{i18n "search.no_results"}}
        @onResetFilters={{this.onResetFilters}}
        @onTextFilterChange={{this.onFilterChange}}
      >
        <:aboveContent>
          <DConditionalLoadingSpinner @condition={{this.loading}} />

          {{#if this.showEmptyList}}
            <PermalinkEmptyList @ctaRoute={{this.newRoute}} />
          {{/if}}
        </:aboveContent>

        <:content as |permalinks|>
          {{#if permalinks.length}}
            <div class="permalink-results">
              <table class="d-table permalinks">
                <thead class="d-table__header">
                  <tr class="d-table__row">
                    <th class="d-table__header-cell">{{i18n
                        "admin.permalink.url"
                      }}</th>
                    <th class="d-table__header-cell">{{i18n
                        "admin.permalink.destination"
                      }}</th>
                  </tr>
                </thead>
                <tbody class="d-table__body">
                  {{#each permalinks as |pl|}}
                    <tr
                      class={{dConcatClass
                        "d-table__row admin-permalink-item"
                        pl.key
                      }}
                    >
                      <td class="d-table__cell --overview">
                        <DButton
                          class="btn-flat"
                          @action={{fn this.copyUrl pl}}
                          @icon="far-clipboard"
                          @title="admin.permalink.copy_to_clipboard"
                        />
                        <span
                          class="admin-permalink-item__url"
                          id="admin-permalink-{{pl.id}}"
                          title={{pl.url}}
                        >{{pl.url}}</span>
                      </td>
                      <td class="d-table__cell --detail destination">
                        {{#if pl.topic_id}}
                          <a href={{pl.topic_url}}>{{pl.topic_title}}</a>
                        {{/if}}
                        {{#if pl.post_id}}
                          <a href={{pl.post_url}}>{{pl.post_topic_title}}
                            #{{pl.post_number}}</a>
                        {{/if}}
                        {{#if pl.category_id}}
                          {{dCategoryLink pl.category}}
                        {{/if}}
                        {{#if pl.tag_id}}
                          <a href={{pl.tag_url}}>{{pl.tag_name}}</a>
                        {{/if}}
                        {{#if pl.external_url}}
                          {{#if pl.linkIsExternal}}
                            {{dIcon "up-right-from-square"}}
                          {{/if}}
                          <a href={{pl.external_url}}>{{pl.external_url}}</a>
                        {{/if}}
                        {{#if pl.user_id}}
                          <a href={{pl.user_url}}>{{pl.username}}</a>
                        {{/if}}
                      </td>
                      <td class="d-table__cell --controls">
                        <div class="d-table__cell-actions">
                          <DButton
                            class="btn-default btn-small admin-permalink-item__edit"
                            @label="admin.config_areas.permalinks.edit"
                            @route={{this.editRoute}}
                            @routeModels={{pl}}
                          />

                          <DMenu
                            @icon="ellipsis-vertical"
                            @identifier="permalink-menu"
                            @title={{i18n "admin.permalink.more_options"}}
                            @triggerClass="btn-default"
                          >
                            <:content>
                              <DDropdownMenu as |dropdown|>
                                <dropdown.item>
                                  <DButton
                                    class="btn-transparent --danger admin-permalink-item__delete"
                                    @action={{fn this.destroyRecord pl}}
                                    @icon="trash-can"
                                    @label="admin.config_areas.permalinks.delete"
                                  />
                                </dropdown.item>
                              </DDropdownMenu>
                            </:content>
                          </DMenu>
                        </div>
                      </td>
                    </tr>
                  {{/each}}
                </tbody>
              </table>
            </div>
          {{/if}}
        </:content>
      </DFilterControls>
    {{else}}
      <PermalinkEmptyList @ctaRoute={{this.newRoute}} />
    {{/if}}
  </template>
}
