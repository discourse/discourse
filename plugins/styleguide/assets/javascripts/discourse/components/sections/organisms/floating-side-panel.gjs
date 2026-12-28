import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import withEventValue from "discourse/helpers/with-event-value";
import DButton from "discourse/ui-kit/d-button";
import DFloatingSidePanel from "discourse/ui-kit/d-floating-side-panel";
import StyleguideComponent from "discourse/plugins/styleguide/discourse/components/styleguide/component";
import Controls from "discourse/plugins/styleguide/discourse/components/styleguide/controls";
import Row from "discourse/plugins/styleguide/discourse/components/styleguide/controls/row";
import Toggle from "discourse/plugins/styleguide/discourse/components/styleguide/controls/toggle";
import StyleguideExample from "discourse/plugins/styleguide/discourse/components/styleguide-example";

export default class FloatingSidePanel extends Component {
  @tracked isOpen = false;
  @tracked fullHeight = false;
  @tracked closeOnClickOutside = false;
  @tracked title = "Release notes";
  @tracked byline = "Updated today";

  @action
  open() {
    this.isOpen = true;
  }

  @action
  close() {
    this.isOpen = false;
  }

  @action
  toggleFullHeight() {
    this.fullHeight = !this.fullHeight;
  }

  @action
  toggleCloseOnClickOutside() {
    this.closeOnClickOutside = !this.closeOnClickOutside;
  }

  <template>
    {{! eslint-disable ember/template-no-potential-path-strings }}

    <StyleguideExample
      @description="On desktop, a panel that shows information over the side of the page without blocking it. On mobile it is a regular modal, and `@fullHeight` and `@closeOnClickOutside` have no effect. Keep interaction inside it light. The byline and the footer are optional."
      @title="<DFloatingSidePanel>"
    >
      <StyleguideComponent>
        <DButton
          class="btn-default"
          @action={{this.open}}
          @translatedLabel="Open panel"
        />

        {{#if this.isOpen}}
          <DFloatingSidePanel
            @byline={{this.byline}}
            @closeOnClickOutside={{this.closeOnClickOutside}}
            @fullHeight={{this.fullHeight}}
            @onClose={{this.close}}
            @title={{this.title}}
            as |panel|
          >
            <panel.Body>
              By default the panel is as tall as this text. With full height it
              fills the side of the page.
            </panel.Body>
            <panel.Footer>
              Version 2.1
            </panel.Footer>
          </DFloatingSidePanel>
        {{/if}}
      </StyleguideComponent>

      <Controls>
        <Row @name="@fullHeight">
          <Toggle
            @action={{this.toggleFullHeight}}
            @enabled={{this.fullHeight}}
          />
        </Row>
        <Row @name="@closeOnClickOutside">
          <Toggle
            @action={{this.toggleCloseOnClickOutside}}
            @enabled={{this.closeOnClickOutside}}
          />
        </Row>
        <Row @name="@title">
          <input
            type="text"
            value={{this.title}}
            {{on "input" (withEventValue (fn (mut this.title)))}}
          />
        </Row>
        <Row @name="@byline">
          <input
            type="text"
            value={{this.byline}}
            {{on "input" (withEventValue (fn (mut this.byline)))}}
          />
        </Row>
      </Controls>
    </StyleguideExample>
  </template>
}
