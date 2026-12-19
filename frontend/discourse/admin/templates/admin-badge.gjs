import AdminBadgesShow from "discourse/admin/components/admin-badges-show";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="badges">
    <AdminBadgesShow @badge={{@model}} @controller={{@controller}} />
  </AdminDetailPage>
</template>
