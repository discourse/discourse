import NewFeatureDetails from "discourse/admin/components/dashboard-new-feature-details";
import DModal from "discourse/ui-kit/d-modal";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const NewFeatureModal = <template>
  <DModal
    class="admin-new-feature-modal"
    @closeModal={{@closeModal}}
    @title={{@model.item.title}}
  >
    <:body>
      <img
        alt={{@model.item.title}}
        class="admin-new-feature-modal__screenshot"
        src={{@model.item.screenshot_url}}
      />
      <NewFeatureDetails @item={{@model.item}}>
        <a
          href={{@model.item.screenshot_url}}
          rel="noopener noreferrer"
          target="_blank"
        >{{dIcon "far-image"}} {{i18n "lightbox.open"}}</a>
      </NewFeatureDetails>
    </:body>
  </DModal>
</template>;

export default NewFeatureModal;
