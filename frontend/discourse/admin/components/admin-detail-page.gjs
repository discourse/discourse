import AdminDetailBreadcrumbs from "discourse/admin/components/admin-detail-breadcrumbs";

/**
 * A detail page under a feature tab (a new or edited record), listed in the
 * tab's `details` in the registry. It has no page header of its own: the
 * feature's breadcrumbs down to the tab, then the page.
 */
const AdminDetailPage = <template>
  <AdminDetailBreadcrumbs />
  <div class="admin-container admin-config-page__main-area {{@className}}">
    {{yield}}
  </div>
</template>;

export default AdminDetailPage;
