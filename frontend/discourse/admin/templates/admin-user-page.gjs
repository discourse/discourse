import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminUserIndex from "discourse/admin/templates/admin-user/index";

export default <template>
  <AdminDetailPage @className="admin-user-page">
    <section>
      <AdminUserIndex @controller={{@controller}} @model={{@model}} />
    </section>
  </AdminDetailPage>
</template>
