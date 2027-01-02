import PluginOutlet from "discourse/components/plugin-outlet";
import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";

// Spike: a detail page under a feature tab (a user, an API key) has no
// page header of its own: the feature's breadcrumbs, then the page. `@outlet`
// is its feature's `outlet`, so a plugin that replaces one replaces both.
const AdminDetailPage = <template>
  <div class="admin-detail-page__breadcrumbs">
    <DBreadcrumbsContainer />
  </div>
  <div class="admin-container admin-config-page__main-area {{@className}}">
    {{#if @outlet}}
      <PluginOutlet @name={{@outlet}}>{{yield}}</PluginOutlet>
    {{else}}
      {{yield}}
    {{/if}}
  </div>
</template>;

export default AdminDetailPage;
