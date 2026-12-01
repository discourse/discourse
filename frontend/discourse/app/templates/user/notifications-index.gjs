import { array, hash } from "@ember/helper";
import PluginOutlet from "discourse/components/plugin-outlet";
import MenuItem from "discourse/components/user-menu/menu-item";
import lazyHash from "discourse/helpers/lazy-hash";
import NotificationsFilter from "discourse/select-kit/components/notifications-filter";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default <template>
  {{#if @controller.model.error}}
    <div class="item error">
      {{#if @controller.model.forbidden}}
        {{i18n "errors.reasons.forbidden"}}
      {{else}}
        {{i18n "errors.desc.unknown"}}
      {{/if}}
    </div>
  {{else if @controller.doesNotHaveNotifications}}
    <PluginOutlet @name="user-notifications-empty-state">
      <DEmptyState
        @body={{@controller.emptyStateBody}}
        @title={{i18n "user.no_notifications_page_title"}}
      />
    </PluginOutlet>
  {{else}}
    <PluginOutlet @name="user-notifications-above-filter" />
    <div class="user-notifications-filter">
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          @clearMode="never"
          @identifier="notifications-filter"
          @onChange={{@controller.updateFilter}}
          @options={{array
            (hash id="all" name=(i18n "user.user_notifications.filters.all"))
            (hash id="read" name=(i18n "user.user_notifications.filters.read"))
            (hash
              id="unread" name=(i18n "user.user_notifications.filters.unread")
            )
          }}
          @selectedIcon="check"
          @texts={{hash
            ariaLabel=(i18n "user.user_notifications.filters.filter_by")
          }}
          @value={{@controller.filter}}
          @variant="static"
        >
          <:selection as |option|>
            {{! The field's name is this caption, so screen readers skip it here. }}
            <span aria-hidden="true" class="user-notifications-filter__caption">
              {{~i18n "user.user_notifications.filters.filter_by"~}}
            </span>
            <span class="user-notifications-filter__value">
              {{~option.label~}}
            </span>
          </:selection>
        </DSelect>
      {{else}}
        <NotificationsFilter
          @onChange={{@controller.updateFilter}}
          @value={{@controller.filter}}
        />
      {{/if}}
      <PluginOutlet
        @name="user-notifications-after-filter"
        @outletArgs={{lazyHash items=@controller.items}}
      />
    </div>

    {{#if @controller.nothingFound}}
      <div class="alert alert-info">{{i18n "notifications.empty"}}</div>
    {{else}}
      <div
        class={{dConcatClass
          "user-notifications-list"
          (if @controller.siteSettings.show_user_menu_avatars "show-avatars")
        }}
      >
        {{#each @controller.items as |item|}}
          <MenuItem @item={{item}} />
        {{/each}}
        <DConditionalLoadingSpinner @condition={{@controller.loading}} />
        <PluginOutlet
          @name="user-notifications-list-bottom"
          @outletArgs={{lazyHash controller=@controller}}
        />
      </div>
    {{/if}}
  {{/if}}
</template>
