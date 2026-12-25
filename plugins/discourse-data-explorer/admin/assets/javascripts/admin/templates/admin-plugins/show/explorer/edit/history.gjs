import BackButton from "discourse/components/back-button";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";
import QueryHistory from "discourse/plugins/discourse-data-explorer/discourse/components/query-history";

export default <template>
  <div class="admin-detail query-history-page">
    <BackButton
      @label="explorer.history.back"
      @model={{@model.query.id}}
      @route="adminPlugins.show.explorer.edit"
    />

    <DPageSubheader
      @descriptionLabel={{i18n
        "explorer.history.description"
        name=@model.query.name
      }}
      @titleLabel={{i18n "explorer.history.title"}}
    />

    <QueryHistory @query={{@model.query}} @versions={{@model.versions}} />
  </div>
</template>
