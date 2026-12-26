import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import EditHeader from "discourse/admin/components/form-template/edit-header";
import Translations from "discourse/admin/components/form-template/translations";

export default <template>
  <AdminDetailPage @className="form-template-translations">
    <EditHeader @template={{@model}} />
    <Translations @model={{@model}} />
  </AdminDetailPage>
</template>
