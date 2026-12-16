import EditHeader from "discourse/admin/components/form-template/edit-header";
import Translations from "discourse/admin/components/form-template/translations";

export default <template>
  <EditHeader @template={{@controller.model}} />
  <Translations @model={{@controller.model}} />
</template>
