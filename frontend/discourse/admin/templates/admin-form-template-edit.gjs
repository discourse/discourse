import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import EditHeader from "discourse/admin/components/form-template/edit-header";
import Form from "discourse/admin/components/form-template/form";

export default <template>
  <AdminDetailPage @className="edit-form-template">
    <EditHeader @template={{@model}} />
    <Form @model={{@model}} />
  </AdminDetailPage>
</template>
