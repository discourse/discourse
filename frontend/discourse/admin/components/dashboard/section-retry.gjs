import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default <template>
  <div
    class="db-skeleton__error"
    role={{if @loading "status" "alert"}}
    ...attributes
  >
    <p>
      {{#if @loading}}
        {{i18n "admin.dashboard.loading_section" section=@section}}
      {{else}}
        {{or
          @message
          (i18n "admin.dashboard.section_fetch_error" section=@section)
        }}
      {{/if}}
    </p>
    <DButton
      class="btn-default btn-small"
      @action={{@retry}}
      @isLoading={{@loading}}
      @label={{or @retryLabel "admin.dashboard.retry_section"}}
    />
  </div>
</template>
