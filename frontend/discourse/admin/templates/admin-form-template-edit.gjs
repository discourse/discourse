import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import EditHeader from "discourse/admin/components/form-template/edit-header";
import Form from "discourse/admin/components/form-template/form";

export default <template>
  <AdminDetailPage>
    <div class="edit-form-template">
      <EditHeader @template={{@controller.model}} />
      <Form @model={{@controller.model}} />
    </div>
  </AdminDetailPage>
</template>
