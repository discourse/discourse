import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { TOAST } from "discourse/float-kit/lib/constants";
import withEventValue from "discourse/helpers/with-event-value";
import DButton from "discourse/ui-kit/d-button";
import DIconGridPicker from "discourse/ui-kit/d-icon-grid-picker";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import { i18n } from "discourse-i18n";
import StyleguideComponent from "discourse/plugins/styleguide/discourse/components/styleguide/component";
import Controls from "discourse/plugins/styleguide/discourse/components/styleguide/controls";
import Row from "discourse/plugins/styleguide/discourse/components/styleguide/controls/row";
import StyleguideExample from "discourse/plugins/styleguide/discourse/components/styleguide-example";

const themes = [
  { name: "default", label: "styleguide.sections.toasts.show_default" },
  { name: "success", label: "styleguide.sections.toasts.show_success" },
  { name: "warning", label: "styleguide.sections.toasts.show_warning" },
  { name: "info", label: "styleguide.sections.toasts.show_info" },
  { name: "error", label: "styleguide.sections.toasts.show_error" },
];

const ToggleRow = <template>
  <Row @name={{@name}}>
    <DToggleSwitch
      aria-label={{@name}}
      @state={{@state}}
      {{on "click" (fn @onChange (not @state))}}
    />
  </Row>
</template>;

const ToastCustomComponent = <template>
  <div class="my-custom-component" ...attributes>
    {{i18n "styleguide.sections.toasts.custom_message" foo=@data.foo}}
  </div>
</template>;

function exampleButton(label, message) {
  return {
    label,
    onClick() {
      // eslint-disable-next-line no-alert
      alert(message);
    },
  };
}

export default class Toasts extends Component {
  @service toasts;

  @tracked title = i18n("styleguide.sections.toasts.example_title");
  @tracked message = i18n("styleguide.sections.toasts.example_message");
  @tracked duration = TOAST.options.duration;
  @tracked autoClose = TOAST.options.autoClose;
  @tracked showProgressBar = TOAST.options.showProgressBar;
  @tracked class;
  @tracked action = true;
  @tracked cancel = false;
  @tracked icon;

  get toastOptions() {
    return {
      duration: this.duration,
      autoClose: this.autoClose,
      class: this.class,
    };
  }

  @action
  showCustomComponentToast() {
    this.toasts.show({
      ...this.toastOptions,
      component: ToastCustomComponent,
      data: { foo: 1 },
    });
  }

  @action
  showToast(theme) {
    const { title, message, icon } = this;
    const data = { title, message, icon };

    if (this.action) {
      data.action = exampleButton(
        i18n("styleguide.sections.toasts.ok"),
        i18n("styleguide.sections.toasts.closing", { title })
      );
    }

    if (this.cancel) {
      data.cancel = exampleButton(
        i18n("cancel"),
        i18n("styleguide.sections.toasts.cancelled")
      );
    }

    this.toasts[theme]({
      ...this.toastOptions,
      showProgressBar: this.showProgressBar,
      data,
    });
  }

  <template>
    <StyleguideExample @title={{i18n "styleguide.sections.toasts.service"}}>
      {{#each themes as |theme|}}
        <StyleguideComponent @tag={{theme.name}}>
          <:actions>
            <DButton
              @action={{fn this.showToast theme.name}}
              @label={{theme.label}}
            />
          </:actions>
        </StyleguideComponent>
      {{/each}}

      <StyleguideComponent @tag={{i18n "styleguide.sections.toasts.custom"}}>
        <:actions>
          <DButton
            @action={{this.showCustomComponentToast}}
            @label="styleguide.sections.toasts.show_custom"
          />
        </:actions>
      </StyleguideComponent>

      <Controls>
        <ToggleRow
          @name="[@options.autoClose]"
          @onChange={{fn (mut this.autoClose)}}
          @state={{this.autoClose}}
        />
        <ToggleRow
          @name="[@options.showProgressBar]"
          @onChange={{fn (mut this.showProgressBar)}}
          @state={{this.showProgressBar}}
        />
        {{#if this.autoClose}}
          <Row @name="[@options.duration]">
            <DNativeSelect
              aria-label="[@options.duration]"
              @includeNone={{false}}
              @onChange={{fn (mut this.duration)}}
              @value={{this.duration}}
              as |select|
            >
              {{#each (array "short" "long" "extra-long") as |duration|}}
                <select.Option @value={{duration}}>{{duration}}</select.Option>
              {{/each}}
            </DNativeSelect>
          </Row>
        {{/if}}
        <Row @name="[@options.class]">
          <input
            aria-label="[@options.class]"
            type="text"
            value={{this.class}}
            {{on "input" (withEventValue (fn (mut this.class)))}}
          />
        </Row>
        <Row>
          <b>{{i18n "styleguide.sections.toasts.model_props"}}</b>
        </Row>
        <Row @name="[@options.data.title]">
          <input
            aria-label="[@options.data.title]"
            type="text"
            value={{this.title}}
            {{on "input" (withEventValue (fn (mut this.title)))}}
          />
        </Row>
        <Row @name="[@options.data.message]">
          <input
            aria-label="[@options.data.message]"
            type="text"
            value={{this.message}}
            {{on "input" (withEventValue (fn (mut this.message)))}}
          />
        </Row>
        <Row @name="[@options.data.icon]">
          <DIconGridPicker
            @onChange={{fn (mut this.icon)}}
            @value={{this.icon}}
          />
        </Row>
        <ToggleRow
          @name={{i18n "styleguide.sections.toasts.with_action"}}
          @onChange={{fn (mut this.action)}}
          @state={{this.action}}
        />
        <ToggleRow
          @name={{i18n "styleguide.sections.toasts.with_cancel"}}
          @onChange={{fn (mut this.cancel)}}
          @state={{this.cancel}}
        />
      </Controls>
    </StyleguideExample>
  </template>
}
