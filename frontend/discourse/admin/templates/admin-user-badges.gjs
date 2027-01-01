import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminUserBadges from "discourse/admin/templates/admin-user/badges";

export default <template>
  <AdminDetailPage @className="admin-user-badges">
    <section>
      <AdminUserBadges @controller={{@controller}} @model={{@model}} />
    </section>
  </AdminDetailPage>
</template>
