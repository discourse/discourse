import getURL from "discourse/lib/get-url";
import dIcon from "discourse/ui-kit/helpers/d-icon";

// Spike: a compact link to an admin page, for Home and History.
const AdminFeatureTile = <template>
  <a
    class="admin-feature-tile"
    href={{getURL @page.url}}
    rel={{if @page.external "noopener noreferrer"}}
    target={{if @page.external "_blank"}}
  >
    <span class="admin-feature-tile__icon">{{dIcon @page.icon}}</span>
    <span class="admin-feature-tile__text">
      <span class="admin-feature-tile__title">{{@page.title}}</span>
      {{#if @page.description}}
        <span
          class="admin-feature-tile__description"
        >{{@page.description}}</span>
      {{/if}}
      {{#if @page.meta}}
        <span class="admin-feature-tile__meta">{{@page.meta}}</span>
      {{/if}}
    </span>
  </a>
</template>;

export default AdminFeatureTile;
