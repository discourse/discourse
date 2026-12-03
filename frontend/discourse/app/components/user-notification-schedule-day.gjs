import Component from "@glimmer/component";
import { concat, hash } from "@ember/helper";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class UserNotificationScheduleDay extends Component {
  @service siteSettings;

  <template>
    {{#let (i18n (concat "user.notification_schedule." @day)) as |dayLabel|}}
      <tr class="day {{dayLabel}}">
        <td class="day-label">{{dayLabel}}</td>
        <td class="starts-at">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              @clearMode="never"
              @onChange={{@onChangeStartTime}}
              @options={{@startTimeOptions}}
              @texts={{hash
                ariaLabel=(i18n
                  "user.notification_schedule.start_time" day=dayLabel
                )
              }}
              @value={{@startTimeValue}}
              @valueField="value"
            />
          {{else}}
            <ComboBox
              @content={{@startTimeOptions}}
              @onChange={{@onChangeStartTime}}
              @value={{@startTimeValue}}
              @valueProperty="value"
            />
          {{/if}}
        </td>
        {{#if @endTimeOptions}}
          <td class="to">{{i18n "user.notification_schedule.to"}}</td>
          <td class="ends-at">
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                @clearMode="never"
                @onChange={{@onChangeEndTime}}
                @options={{@endTimeOptions}}
                @texts={{hash
                  ariaLabel=(i18n
                    "user.notification_schedule.end_time" day=dayLabel
                  )
                }}
                @value={{@endTimeValue}}
                @valueField="value"
              />
            {{else}}
              <ComboBox
                @content={{@endTimeOptions}}
                @onChange={{@onChangeEndTime}}
                @value={{@endTimeValue}}
                @valueProperty="value"
              />
            {{/if}}
          </td>
        {{/if}}
      </tr>
    {{/let}}
  </template>
}
