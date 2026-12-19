import DBreadcrumbsContainer from "discourse/ui-kit/d-breadcrumbs-container";

// Spike (U1): a detail page under a feature tab (a user, an API key) has no
// page header of its own: the feature's breadcrumbs, then the page.
const AdminDetailPage = <template>
  <div class="admin-detail-page__breadcrumbs">
    <DBreadcrumbsContainer />
  </div>
  <div class="admin-container admin-config-page__main-area {{@className}}">
    {{yield}}
  </div>
</template>;

export default AdminDetailPage;
