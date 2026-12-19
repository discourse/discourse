import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminReportsShow from "discourse/admin/templates/admin-reports/show";

export default <template>
  <AdminDetailPage @className="admin-report-page">
    <AdminReportsShow @controller={{@controller}} @model={{@model}} />
  </AdminDetailPage>
</template>
