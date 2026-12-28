import VersionsManager from "discourse/plugins/discourse-workflows/admin/components/workflows/version/manager";

export default <template>
  <VersionsManager @workflow={{@controller.model.workflow}} />
</template>
