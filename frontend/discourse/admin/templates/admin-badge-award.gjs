import AdminBadgesAward from "discourse/admin/components/admin-badges-award";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="badges">
    <AdminBadgesAward @badge={{@model}} @controller={{@controller}} />
  </AdminDetailPage>
</template>
