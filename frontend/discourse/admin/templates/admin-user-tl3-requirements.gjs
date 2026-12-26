import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminUserTl3Requirements from "discourse/admin/templates/admin-user/tl3-requirements";

export default <template>
  <AdminDetailPage @className="admin-user-tl3-requirements">
    <section>
      <AdminUserTl3Requirements @controller={{@controller}} @model={{@model}} />
    </section>
  </AdminDetailPage>
</template>
