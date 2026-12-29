import WebhooksForm from "discourse/admin/components/admin-config-areas/webhooks-form";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";

export default <template>
  <AdminDetailPage @className="admin-web-hooks" @outlet="admin-web-hooks">
    <WebhooksForm @webhook={{@controller.model}} />
  </AdminDetailPage>
</template>
