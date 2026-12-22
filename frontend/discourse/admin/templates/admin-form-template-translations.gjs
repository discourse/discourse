import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import EditHeader from "discourse/admin/components/form-template/edit-header";
import Translations from "discourse/admin/components/form-template/translations";

export default <template>
  <AdminDetailPage>
    <EditHeader @template={{@controller.model}} />
    <Translations @model={{@controller.model}} />
  </AdminDetailPage>
</template>
