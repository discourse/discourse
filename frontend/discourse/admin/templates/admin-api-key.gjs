import ApiKeysShow from "discourse/admin/components/admin-config-areas/api-keys-show";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="admin-api-keys" @outlet="admin-api-keys">
    <ApiKeysShow @apiKey={{@controller.model}} />
  </AdminDetailPage>
</template>
