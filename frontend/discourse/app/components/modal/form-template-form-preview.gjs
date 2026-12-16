import Wrapper from "discourse/components/form-template-field/wrapper";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

const FormTemplateFormPreview = <template>
  <DModal
    class="form-template-form-preview-modal"
    @closeModal={{@closeModal}}
    @title={{i18n "admin.form_templates.preview_modal.title"}}
  >
    <:body>
      <Wrapper @content={{@content}} @translations={{@translations}} />
    </:body>
  </DModal>
</template>;

export default FormTemplateFormPreview;
