import getURL from "discourse/lib/get-url";
import DIcon from "discourse/ui-kit/helpers/d-icon";

const MAX_TABS = 4;

const AdminFeatureCard = <template>
  <a
    class="admin-feature-card {{if @item.shortcut '--shortcut'}}"
    data-feature-id={{@item.id}}
    href={{getURL @item.href}}
  >
    <div class="admin-feature-card__header">
      <span class="admin-feature-card__icon">{{DIcon @item.icon}}</span>
      <h3 class="admin-feature-card__title">{{@item.name}}</h3>
      {{#if @item.isNew}}
        <span class="admin-feature-card__badge">New</span>
      {{/if}}
      {{#if @item.ai}}
        <span class="admin-feature-card__badge --ai">AI</span>
      {{/if}}
      {{#if @item.shortcut}}
        <span class="admin-feature-card__shortcut">{{DIcon
            "up-right-from-square"
          }}</span>
      {{/if}}
    </div>
    {{#if @item.description}}
      <p class="admin-feature-card__description">{{@item.description}}</p>
    {{/if}}
    {{#if @item.tabs}}
      <ul class="admin-feature-card__tabs">
        {{#each (visibleTabs @item.tabs) as |tab|}}
          <li class="admin-feature-card__tab">{{tab}}</li>
        {{/each}}
        {{#if (hiddenTabCount @item.tabs)}}
          <li class="admin-feature-card__tab --more">+{{hiddenTabCount
              @item.tabs
            }}</li>
        {{/if}}
      </ul>
    {{/if}}
  </a>
</template>;

function visibleTabs(tabs) {
  return tabs.slice(0, MAX_TABS);
}

function hiddenTabCount(tabs) {
  return Math.max(tabs.length - MAX_TABS, 0);
}

export default AdminFeatureCard;
