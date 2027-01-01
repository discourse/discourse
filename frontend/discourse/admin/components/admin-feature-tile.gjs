import getURL from "discourse/lib/get-url";
import dIcon from "discourse/ui-kit/helpers/d-icon";

// A compact link to an admin page.
const AdminFeatureTile = <template>
  <a
    class="admin-feature-tile"
    href={{getURL @page.url}}
    rel={{if @page.external "noopener noreferrer"}}
    target={{if @page.external "_blank"}}
  >
    <span class="admin-feature-tile__header">
      <span class="admin-feature-card__icon">{{dIcon @page.icon}}</span>
      <span class="admin-feature-tile__title">{{@page.title}}</span>
    </span>
    {{#if @page.description}}
      <span class="admin-feature-tile__description">{{@page.description}}</span>
    {{/if}}
    {{#if @page.meta}}
      <span class="admin-feature-tile__meta">{{@page.meta}}</span>
    {{/if}}
  </a>
</template>;

export default AdminFeatureTile;
