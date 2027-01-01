import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminPermalinkForm from "discourse/admin/components/admin-permalink-form";

// The feature tab loads its own list, so there's no list to update here.
export default <template>
  <AdminDetailPage @className="admin-permalinks">
    <AdminPermalinkForm @permalink={{@model}} />
  </AdminDetailPage>
</template>
