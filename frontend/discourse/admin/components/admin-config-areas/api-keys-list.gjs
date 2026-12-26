import { LinkTo } from "@ember/routing";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import ApiKeyItem from "discourse/admin/components/api-key-item";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const ApiKeysList = <template>
  <div class="container admin-api_keys">
    {{#if (or @filters.created_by_id @filters.username @filters.uses_default)}}
      <div class="admin-api_keys__filter">
        {{#if @filters.created_by_id}}
          <div>{{i18n "admin.bot_roles.key_filter"}}</div>
        {{/if}}
        {{#if @filters.username}}
          <div>{{i18n
              "admin.api_keys.filtered_by_username"
              username=@filters.username
            }}</div>
        {{/if}}
        {{#if @filters.uses_default}}
          <div>{{i18n "admin.api_keys.filtered_by_uses_default"}}</div>
        {{/if}}
        {{#if @onShowAll}}
          <DButton
            class="btn-transparent btn-small admin-api_keys__show-all"
            @action={{@onShowAll}}
            @icon="xmark"
            @label="admin.api_keys.show_all"
          />
        {{else}}
          <LinkTo
            class="btn btn-transparent btn-small"
            @query={{hash
              created_by_id=null
              created_from=null
              created_through=null
              username=null
              uses_default=null
            }}
            @route="adminApiKeys.index"
          >
            {{dIcon "xmark"}}
            {{i18n "admin.api_keys.show_all"}}
          </LinkTo>
        {{/if}}
      </div>
    {{/if}}

    {{#if @apiKeys.content.length}}
      <table class="d-table admin-api_keys__items">
        <thead class="d-table__header">
          <tr class="d-table__row">
            <th class="d-table__header-cell">{{i18n "admin.api.key"}}</th>
            <th class="d-table__header-cell">{{i18n "admin.api.user"}}</th>
            <th class="d-table__header-cell">{{i18n "admin.api.scope"}}</th>
            <th class="d-table__header-cell">{{i18n
                "admin.api_keys.ip_access.title"
              }}</th>
            <th
              aria-sort={{if
                (eq @order "created_at")
                (if @asc "ascending" "descending")
                "none"
              }}
              class="d-table__header-cell"
            >
              <button
                class="admin-api_keys__sort-button"
                type="button"
                {{on "click" (fn @onSort "created_at")}}
              >
                {{i18n "admin.api.created"}}
                {{dIcon
                  (if
                    (eq @order "created_at")
                    (if @asc "chevron-up" "chevron-down")
                    "chevron-down"
                  )
                  class=(if (eq @order "created_at") "" "is-hidden")
                }}
              </button>
            </th>
            <th
              aria-sort={{if
                (eq @order "last_used_at")
                (if @asc "ascending" "descending")
                "none"
              }}
              class="d-table__header-cell"
            >
              <button
                class="admin-api_keys__sort-button"
                type="button"
                {{on "click" (fn @onSort "last_used_at")}}
              >
                {{i18n "admin.api.last_used"}}
                {{dIcon
                  (if
                    (eq @order "last_used_at")
                    (if @asc "chevron-up" "chevron-down")
                    "chevron-down"
                  )
                  class=(if (eq @order "last_used_at") "" "is-hidden")
                }}
              </button>
            </th>
            <th class="d-table__header-cell">{{i18n "admin.api.expires"}}</th>
            <th class="d-table__header-cell"></th>
          </tr>
        </thead>
        <tbody class="d-table__body">
          {{#each @apiKeys.content as |apiKey|}}
            <ApiKeyItem
              @apiKey={{apiKey}}
              @filters={{@filters}}
              @onRevoked={{@onRevoked}}
            />
          {{/each}}
        </tbody>
      </table>
      {{#if @apiKeys.loadMoreUrl}}
        <DButton
          class="btn-default admin-api_keys__load-more"
          @action={{@loadMore}}
          @isLoading={{@apiKeys.loadingMore}}
          @label="admin.api_keys.load_more"
        />
      {{/if}}
    {{else if @filters.created_by_id}}
      <AdminConfigAreaEmptyList @emptyLabel="admin.bot_roles.no_created_keys" />
    {{else if @filters.username}}
      <AdminConfigAreaEmptyList @emptyLabel="admin.api_keys.no_keys_for_user" />
    {{else if @filters.uses_default}}
      <AdminConfigAreaEmptyList
        @emptyLabel="admin.api_keys.no_keys_using_default"
      />
    {{else}}
      <AdminConfigAreaEmptyList
        @ctaClass="admin-api_keys__add-api_key"
        @ctaLabel="admin.api_keys.add"
        @ctaRoute={{or @newKeyRoute "adminApiKeys.new"}}
        @emptyLabel="admin.api_keys.no_api_keys"
      />
    {{/if}}
  </div>
</template>;

export default ApiKeysList;
