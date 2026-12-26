import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import EditHeader from "discourse/admin/components/form-template/edit-header";
import Form from "discourse/admin/components/form-template/form";
import InfoHeader from "discourse/admin/components/form-template/info-header";

export default <template>
  <AdminDetailPage>
    <div class="new-form-template">
      <EditHeader />
      <InfoHeader />
      <Form />
    </div>
  </AdminDetailPage>
</template>
