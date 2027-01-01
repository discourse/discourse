import sinon from "sinon";
import DScroll from "discourse/float-kit/components/d-scroll";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

export const SCROLLBAR_THICKNESS = "--d-scroll-ua-scrollbar-thickness";
export const SCROLL_CONTAINER = "[data-d-scroll~='scroll-container']";

export const ScrollView = <template>
  <DScroll.Root as |scroll|>
    {{#unless @hidden}}
      <DScroll.View
        @axis={{@axis}}
        @controller={{scroll}}
        @nativeFocusScrollPrevention={{@nativeFocusScrollPrevention}}
        @onFocusInside={{@onFocusInside}}
        @onScrollStart={{@onScrollStart}}
        @safeArea="none"
        @scrollGesture={{@scrollGesture}}
        @scrollGestureOvershoot={{@scrollGestureOvershoot}}
        @scrollGestureTrap={{@scrollGestureTrap}}
      >
        <DScroll.Content @controller={{scroll}}>
          {{yield}}
        </DScroll.Content>
      </DScroll.View>
    {{/unless}}
  </DScroll.Root>
</template>;

export function setupDScrollTest(hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.originalScrollbarThickness =
      document.body.style.getPropertyValue(SCROLLBAR_THICKNESS);
  });

  hooks.afterEach(function () {
    document.body.style.setProperty(
      SCROLLBAR_THICKNESS,
      this.originalScrollbarThickness
    );
    sinon.restore();
  });
}
