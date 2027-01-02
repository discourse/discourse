import AdminBadgesAward from "discourse/admin/components/admin-badges-award";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <div class="badges">
    <AdminDetailPage>
      <AdminBadgesAward @badge={{@model}} @controller={{@controller}} />
    </AdminDetailPage>
  </div>
</template>
