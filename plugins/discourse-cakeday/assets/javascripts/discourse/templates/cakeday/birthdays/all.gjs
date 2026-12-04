import { fn } from "@ember/helper";
import ComboBox from "discourse/select-kit/components/combo-box";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import UserInfoList from "../../../components/user-info-list.gjs";

function changeMonth(controller, month) {
  controller.set("month", month);
}

export default <template>
  <DLoadMore @action={{@controller.loadMore}} @selector=".user-info">
    <div class="cakeday-months">
      <h2 class="cakeday-header" id="cakeday-birthdays-month-label">
        {{~i18n "birthdays.month.title"~}}
      </h2>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          class="cakeday-month"
          @ariaLabelledBy="cakeday-birthdays-month-label"
          @clearMode="never"
          @onChange={{fn changeMonth @controller}}
          @options={{@controller.months}}
          @value={{@controller.month}}
          @valueField="value"
        />
      {{else}}
        <ComboBox
          @content={{@controller.months}}
          @none="cakeday.none"
          @onChange={{fn changeMonth @controller}}
          @value={{@controller.month}}
          @valueAttribute="value"
        />
      {{/if}}
    </div>

    <DConditionalLoadingSpinner @condition={{@controller.model.loading}}>
      <UserInfoList @isBirthday={{true}} @users={{@controller.model}}>
        {{i18n "birthdays.month.empty"}}
      </UserInfoList>
    </DConditionalLoadingSpinner>

    <DConditionalLoadingSpinner @condition={{@controller.model.loadingMore}} />
  </DLoadMore>
</template>
