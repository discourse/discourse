import Component from "@glimmer/component";
import NotificationsFilterControl from "discourse/select-kit/components/notifications-filter";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl, DemoSelection } from "./support.js";

const NotificationsFilter = comparisonControl(NotificationsFilterControl);

export default class NotificationsFilterPair extends Component {
  legacy = new DemoSelection("all");
  current = new DemoSelection("all");

  options = ["all", "read", "unread"].map((id) => ({
    id,
    name: i18n(`user.user_notifications.filters.${id}`),
  }));

  <template>
    <StyleguideSelectPair
      @legacyName="NotificationsFilter"
      @legacyValue={{this.legacy.value}}
      @name="DSelect"
      @value={{this.current.value}}
    >
      <:legacy>
        <NotificationsFilter
          @onChange={{this.legacy.update}}
          @value={{this.legacy.value}}
        />
      </:legacy>
      <:current>
        <DSelect
          @clearMode="never"
          @onChange={{this.current.update}}
          @options={{this.options}}
          @texts={{hash
            caption=(i18n "user.user_notifications.filters.filter_by")
          }}
          @value={{this.current.value}}
          @variant="static"
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
