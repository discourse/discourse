import EditHeader from "discourse/admin/components/form-template/edit-header";
import Form from "discourse/admin/components/form-template/form";

export default <template>
  <div class="edit-form-template">
    <EditHeader @template={{@controller.model}} />
    <Form @model={{@controller.model}} />
  </div>
</template>
