import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Textarea } from "@ember/component";
import { fn, hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import withEventValue from "discourse/helpers/with-event-value";
import { getLoadedFaker } from "discourse/lib/load-faker";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import StyleguideComponent from "discourse/plugins/styleguide/discourse/components/styleguide/component";
import Controls from "discourse/plugins/styleguide/discourse/components/styleguide/controls";
import Row from "discourse/plugins/styleguide/discourse/components/styleguide/controls/row";
import StyleguideExample from "discourse/plugins/styleguide/discourse/components/styleguide-example";

export default class extends Component {
  @service siteSettings;

  @tracked open = false;
  @tracked hideHeader = false;
  @tracked dismissable = true;
  @tracked modalTagName = "div";
  @tracked title = i18n("styleguide.sections.modal.header");
  @tracked body = getLoadedFaker().faker.lorem.lines(5);
  @tracked subtitle = "";
  @tracked flash = "";
  @tracked flashType = "success";

  flashTypes = ["success", "info", "warning", "error"];
  modalTagNames = ["div", "form"];

  flashTypeOptions = this.flashTypes.map((type) => ({ id: type, name: type }));
  modalTagNameOptions = this.modalTagNames.map((tag) => ({
    id: tag,
    name: tag,
  }));

  @action
  toggleHeader() {
    this.hideHeader = !this.hideHeader;
  }

  @action
  toggleDismissable() {
    this.dismissable = !this.dismissable;
  }

  @action
  toggleShowFooter() {
    this.showFooter = !this.showFooter;
  }

  @action
  openModal() {
    this.open = true;
  }

  @action
  closeModal() {
    this.open = false;
  }

  <template>
    {{! eslint-disable ember/template-no-potential-path-strings }}

    <StyleguideExample @title="<DModal>">
      <StyleguideComponent>
        <DButton
          @action={{this.openModal}}
          @label="styleguide.sections.modal.open"
        />

        {{#if this.open}}
          <DModal
            @closeModal={{this.closeModal}}
            @dismissable={{this.dismissable}}
            @errors={{this.errors}}
            @flash={{this.flash}}
            @flashType={{this.flashType}}
            @hideHeader={{this.hideHeader}}
            @subtitle={{this.subtitle}}
            @title={{this.title}}
          >
            <:body>
              {{this.body}}
            </:body>

            <:footer>
              {{i18n "styleguide.sections.modal.footer"}}
            </:footer>
          </DModal>
        {{/if}}
      </StyleguideComponent>

      <Controls>
        <Row @name="@hideHeader">
          <DToggleSwitch
            @state={{this.hideHeader}}
            {{on "click" this.toggleHeader}}
          />
        </Row>
        <Row @name="@dismissable">
          <DToggleSwitch
            @state={{this.dismissable}}
            {{on "click" this.toggleDismissable}}
          />
        </Row>
        <Row @name="@tagName">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              @clearMode="never"
              @onChange={{fn (mut this.modalTagName)}}
              @options={{this.modalTagNameOptions}}
              @texts={{hash ariaLabel="Tag name"}}
              @value={{this.modalTagName}}
              @variant="static"
            />
          {{else}}
            <ComboBox
              @content={{this.modalTagNames}}
              @nameProperty={{null}}
              @onChange={{fn (mut this.modalTagName)}}
              @value={{this.modalTagName}}
              @valueProperty={{null}}
            />
          {{/if}}
        </Row>
        <Row @name="@title">
          <input
            type="text"
            value={{this.title}}
            {{on "input" (withEventValue (fn (mut this.title)))}}
          />
        </Row>
        <Row @name="@subtitle">
          <input
            type="text"
            value={{this.subtitle}}
            {{on "input" (withEventValue (fn (mut this.subtitle)))}}
          />
        </Row>
        <Row @name="<:body>">
          <Textarea @value={{this.body}} />
        </Row>
        <Row @name="@flash">
          <input
            type="text"
            value={{this.flash}}
            {{on "input" (withEventValue (fn (mut this.flash)))}}
          />
        </Row>
        <Row @name="@flashType">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              @clearMode="never"
              @onChange={{fn (mut this.flashType)}}
              @options={{this.flashTypeOptions}}
              @texts={{hash ariaLabel="Flash type"}}
              @value={{this.flashType}}
              @variant="static"
            />
          {{else}}
            <ComboBox
              @content={{this.flashTypes}}
              @nameProperty={{null}}
              @onChange={{fn (mut this.flashType)}}
              @value={{this.flashType}}
              @valueProperty={{null}}
            />
          {{/if}}
        </Row>
      </Controls>
    </StyleguideExample>
  </template>
}
