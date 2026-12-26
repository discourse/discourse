import AdminBadgesShow from "discourse/admin/components/admin-badges-show";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <div class="badges">
    <AdminDetailPage>
      <AdminBadgesShow @badge={{@model}} @controller={{@controller}} />
    </AdminDetailPage>
  </div>
</template>
