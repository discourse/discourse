import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DBottomSheet from "discourse/float-kit/components/d-bottom-sheet";
import DCard from "discourse/float-kit/components/d-card";
import DStack from "discourse/float-kit/components/d-stack";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import StyleguideComponent from "discourse/plugins/styleguide/discourse/components/styleguide/component";
import StyleguideExample from "discourse/plugins/styleguide/discourse/components/styleguide-example";

const scrollItems = Array.from({ length: 100 }, (_, i) => i + 1);

export default class Sheets extends Component {
  @service toasts;

  @tracked controlledSheetPresented = false;

  @action
  exampleToastAction() {
    // eslint-disable-next-line no-alert
    alert(i18n("styleguide.sections.sheets.action_message"));
  }

  @action
  showToast() {
    this.toasts.success({
      showProgressBar: true,
      data: {
        cancel: { label: i18n("cancel") },
        action: {
          label: i18n("styleguide.sections.sheets.toast_action"),
          onClick: this.exampleToastAction,
        },
        title: i18n("styleguide.sections.sheets.toast_title"),
        message: i18n("styleguide.sections.sheets.toast_message"),
      },
    });
  }

  @action
  setControlledSheetPresented(value) {
    this.controlledSheetPresented = value;
  }

  <template>
    <StyleguideExample @title={{i18n "styleguide.sections.sheets.title"}}>
      <StyleguideComponent @tag={{i18n "styleguide.sections.sheets.bottom"}}>
        <DBottomSheet as |bs|>
          <bs.Trigger>
            {{i18n "styleguide.sections.sheets.open_bottom"}}
          </bs.Trigger>
          <bs.Content as |content|>
            <p>{{i18n "styleguide.sections.sheets.bottom_content"}}</p>
            <content.Trigger @action="dismiss">
              {{i18n "close"}}
            </content.Trigger>
          </bs.Content>
        </DBottomSheet>
      </StyleguideComponent>

      <StyleguideComponent
        @tag={{i18n "styleguide.sections.sheets.controlled"}}
      >
        <DButton
          class="btn-default"
          @action={{fn this.setControlledSheetPresented true}}
          @label="styleguide.sections.sheets.open_controlled"
        />
        <DBottomSheet
          @onPresentedChange={{this.setControlledSheetPresented}}
          @presented={{this.controlledSheetPresented}}
          as |bs|
        >
          <bs.Content as |content|>
            <p>{{i18n "styleguide.sections.sheets.controlled_content"}}</p>
            <content.Trigger @action="dismiss">
              {{i18n "close"}}
            </content.Trigger>
          </bs.Content>
        </DBottomSheet>
      </StyleguideComponent>

      <StyleguideComponent
        @tag={{i18n "styleguide.sections.sheets.expandable"}}
      >
        <DBottomSheet @expandable={{true}} as |bs|>
          <bs.Trigger>
            {{i18n "styleguide.sections.sheets.open_expandable"}}
          </bs.Trigger>
          <bs.Content as |content|>
            <input
              aria-label={{i18n "styleguide.sections.sheets.expand_input"}}
              class="bottom-sheet__input"
              placeholder={{i18n "styleguide.sections.sheets.expand_input"}}
              {{on "focus" content.expand}}
            />

            <content.ScrollArea>
              <ul>
                {{#each scrollItems as |item|}}
                  <li>
                    {{i18n "styleguide.sections.sheets.item" number=item}}
                  </li>
                {{/each}}
              </ul>
            </content.ScrollArea>
          </bs.Content>
        </DBottomSheet>
      </StyleguideComponent>

      <StyleguideComponent @tag={{i18n "styleguide.sections.sheets.card"}}>
        <DCard as |card|>
          <card.Trigger>
            {{i18n "styleguide.sections.sheets.open_card"}}
          </card.Trigger>
          <card.Content as |content|>
            <p>{{i18n "styleguide.sections.sheets.card_content"}}</p>
            <content.Trigger @action="dismiss">
              {{i18n "close"}}
            </content.Trigger>
          </card.Content>
        </DCard>
      </StyleguideComponent>

      <StyleguideComponent @tag={{i18n "styleguide.sections.sheets.toast"}}>
        <DButton
          class="btn-default"
          @action={{this.showToast}}
          @label="styleguide.sections.sheets.show_toast"
        />
      </StyleguideComponent>

      <StyleguideComponent @tag={{i18n "styleguide.sections.sheets.stacks"}}>
        <DStack as |stack|>
          <stack.Trigger>
            {{i18n "styleguide.sections.sheets.open_stack"}}
          </stack.Trigger>
          <stack.Content as |content|>
            <p>{{i18n "styleguide.sections.sheets.level" level=1}}</p>
            <content.Stack as |nested|>
              <nested.Trigger>
                {{i18n "styleguide.sections.sheets.open_nested"}}
              </nested.Trigger>
              <nested.Content as |nestedContent|>
                <p>{{i18n "styleguide.sections.sheets.level" level=2}}</p>
                <nestedContent.Stack as |deepNested|>
                  <deepNested.Trigger>
                    {{i18n "styleguide.sections.sheets.open_deep"}}
                  </deepNested.Trigger>
                  <deepNested.Content as |deepNestedContent|>
                    <p>{{i18n "styleguide.sections.sheets.level" level=3}}</p>
                    <deepNestedContent.Trigger @action="dismiss">
                      {{i18n "styleguide.sections.sheets.close_deep"}}
                    </deepNestedContent.Trigger>
                  </deepNested.Content>
                </nestedContent.Stack>
                <nestedContent.Trigger @action="dismiss">
                  {{i18n "styleguide.sections.sheets.close_nested"}}
                </nestedContent.Trigger>
              </nested.Content>
            </content.Stack>
            <content.Trigger @action="dismiss">
              {{i18n "close"}}
            </content.Trigger>
          </stack.Content>
        </DStack>
      </StyleguideComponent>
    </StyleguideExample>
  </template>
}
