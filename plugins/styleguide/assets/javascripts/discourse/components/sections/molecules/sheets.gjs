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

export default class Sheets extends Component {
  @service toasts;

  @tracked controlledSheetPresented = false;

  scrollItems = Array.from({ length: 100 }, (_, i) => i + 1);

  @action
  exampleToastAction() {
    // eslint-disable-next-line no-alert
    alert("exampleToastAction");
  }

  @action
  showToast() {
    this.toasts.success({
      showProgressBar: true,
      data: {
        cancel: { label: i18n("cancel") },
        action: {
          label: "Action",
          onClick: this.exampleToastAction,
        },
        title: "Hello",
        message: "This is a toast",
      },
    });
  }

  @action
  setControlledSheetPresented(value) {
    this.controlledSheetPresented = value;
  }

  <template>
    <StyleguideExample @title="Sheets">
      <StyleguideComponent @tag="bottom">
        <:sample>
          <DBottomSheet as |bs|>
            <bs.Trigger>Open Bottom Sheet</bs.Trigger>
            <bs.Content as |content|>
              <p>Bottom sheet content here</p>
              <content.Trigger @action="dismiss">Close</content.Trigger>
            </bs.Content>
          </DBottomSheet>
        </:sample>
      </StyleguideComponent>

      <StyleguideComponent @tag="controlled">
        <:sample>
          <DButton
            class="btn-default"
            @action={{fn this.setControlledSheetPresented true}}
          >Open Controlled Bottom Sheet</DButton>
          <DBottomSheet
            @onPresentedChange={{this.setControlledSheetPresented}}
            @presented={{this.controlledSheetPresented}}
            as |bs|
          >
            <bs.Content as |content|>
              <p>Controlled bottom sheet content here</p>
              <content.Trigger @action="dismiss">Close</content.Trigger>
            </bs.Content>
          </DBottomSheet>
        </:sample>
      </StyleguideComponent>

      <StyleguideComponent @tag="expandable">
        <:sample>
          <DBottomSheet @expandable={{true}} as |bs|>
            <bs.Trigger>Open Expandable Bottom Sheet</bs.Trigger>
            <bs.Content as |content|>
              <input
                class="bottom-sheet__input"
                placeholder="Focus to expand..."
                {{on "focus" content.expand}}
              />

              <content.ScrollArea>
                <ul>
                  {{#each this.scrollItems as |item|}}
                    <li>Item {{item}}</li>
                  {{/each}}
                </ul>
              </content.ScrollArea>
            </bs.Content>
          </DBottomSheet>
        </:sample>
      </StyleguideComponent>

      <StyleguideComponent @tag="card">
        <:sample>
          <DCard as |card|>
            <card.Trigger>Open Card</card.Trigger>
            <card.Content as |content|>
              <p>Card content here</p>
              <content.Trigger @action="dismiss">Close</content.Trigger>
            </card.Content>
          </DCard>
        </:sample>
      </StyleguideComponent>

      <StyleguideComponent @tag="toast">
        <:sample>
          <DButton class="btn-default" @action={{this.showToast}}>Show toast</DButton>
        </:sample>
      </StyleguideComponent>

      <StyleguideComponent @tag="stacks">
        <:sample>
          <DStack as |stack|>
            <stack.Trigger>Open Stack</stack.Trigger>
            <stack.Content as |content|>
              <p>First level content</p>
              <content.Stack as |nested|>
                <nested.Trigger>Open Nested</nested.Trigger>
                <nested.Content as |nestedContent|>
                  <p>Second level content</p>
                  <nestedContent.Stack as |deepNested|>
                    <deepNested.Trigger>Open Deep Nested</deepNested.Trigger>
                    <deepNested.Content as |deepNestedContent|>
                      <p>Third level content</p>
                      <deepNestedContent.Trigger @action="dismiss">Close Deep
                        Nested</deepNestedContent.Trigger>
                    </deepNested.Content>
                  </nestedContent.Stack>
                  <nestedContent.Trigger @action="dismiss">Close Nested</nestedContent.Trigger>
                </nested.Content>
              </content.Stack>
              <content.Trigger @action="dismiss">Close</content.Trigger>
            </stack.Content>
          </DStack>
        </:sample>
      </StyleguideComponent>
    </StyleguideExample>
  </template>
}
