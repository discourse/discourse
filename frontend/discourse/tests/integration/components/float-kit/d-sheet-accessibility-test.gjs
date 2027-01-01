import { tracked } from "@glimmer/tracking";
import {
  click,
  find,
  render,
  settled,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import DSheet from "discourse/float-kit/components/d-sheet";
import registerSheetLayer from "discourse/float-kit/modifiers/register-sheet-layer";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  assertSheetOpen,
  skipSheetAnimations,
  waitForSheetOpen,
} from "discourse/tests/helpers/d-sheet-helper";

const FocusSheet = <template>
  <DSheet.Root @defaultPresented={{@defaultPresented}} as |sheet|>
    <DSheet.Trigger
      class="background-trigger"
      @sheet={{sheet}}
    >Open</DSheet.Trigger>
    <DSheet.Portal @sheet={{sheet}}>
      <DSheet.View @sheet={{sheet}}>
        <DSheet.Content @sheet={{sheet}} as |ContentTag|>
          <ContentTag>
            <button class="sheet-focus-target" type="button">Content</button>
          </ContentTag>
        </DSheet.Content>
      </DSheet.View>
    </DSheet.Portal>
  </DSheet.Root>
</template>;

const AllowedLayer = <template>
  <div class="allowed-layer" {{registerSheetLayer}}>
    <button class="allowed-layer-button" type="button">Layer</button>
  </div>
</template>;

module(
  "Integration | Component | FloatKit | DSheet | Accessibility",
  function (hooks) {
    setupRenderingTest(hooks);
    hooks.beforeEach(skipSheetAnimations);

    test("an external trigger follows a root that registers or changes ID", async function (assert) {
      const componentId = tracked("other");

      await render(
        <template>
          <DSheet.Trigger class="external-trigger" @forComponent="dialog">
            Open
          </DSheet.Trigger>
          <DSheet.Root
            @componentId={{componentId.value}}
            @sheetRole="dialog"
            as |sheet|
          >
            <DSheet.View @sheet={{sheet}} @shouldRenderView={{true}} />
          </DSheet.Root>
        </template>
      );

      assert
        .dom(".external-trigger")
        .doesNotHaveAttribute("aria-controls", "the target is absent");

      componentId.value = "dialog";
      await settled();
      const view = find("[data-d-sheet~='view']");
      assert
        .dom(".external-trigger")
        .hasAttribute("aria-controls", view.id, "the trigger targets the view")
        .hasAttribute(
          "aria-haspopup",
          "dialog",
          "the trigger advertises the role"
        );

      componentId.value = "other";
      await settled();
      assert
        .dom(".external-trigger")
        .doesNotHaveAttribute("aria-controls", "the old target is released")
        .doesNotHaveAttribute("aria-haspopup", "the old role is released");
    });

    test("the view references only its mounted title and description", async function (assert) {
      const showTitle = tracked(true);
      const showDescription = tracked(true);

      await render(
        <template>
          <DSheet.Root @defaultPresented={{true}} as |sheet|>
            <DSheet.Portal @sheet={{sheet}}>
              <DSheet.View @sheet={{sheet}}>
                <DSheet.Content @sheet={{sheet}} as |ContentTag|>
                  <ContentTag>
                    {{#if showTitle.value}}
                      <DSheet.Title @sheet={{sheet}}>Sheet title</DSheet.Title>
                    {{/if}}
                    {{#if showDescription.value}}
                      <DSheet.Description @sheet={{sheet}}>
                        Sheet description
                      </DSheet.Description>
                    {{/if}}
                    <p>Content</p>
                  </ContentTag>
                </DSheet.Content>
              </DSheet.View>
            </DSheet.Portal>
          </DSheet.Root>
        </template>
      );
      await waitForSheetOpen();

      const view = find("[data-d-sheet~='view']");
      const title = find(".d-sheet__title");
      const description = find(".d-sheet__description");
      assert.dom(title).hasText("Sheet title");
      assert.dom(description).hasText("Sheet description");
      assert
        .dom(view)
        .hasAttribute("aria-labelledby", title.id)
        .hasAttribute("aria-describedby", description.id);

      showTitle.value = false;
      await settled();
      assert
        .dom(view)
        .doesNotHaveAttribute("aria-labelledby")
        .hasAttribute("aria-describedby", description.id);

      showDescription.value = false;
      await settled();
      assert.dom(view).doesNotHaveAttribute("aria-describedby");
    });

    test("a registered layer can take focus and return it without dismissing the sheet", async function (assert) {
      const showLayer = tracked(true);

      await render(
        <template>
          {{#if showLayer.value}}
            <AllowedLayer />
          {{/if}}
          <FocusSheet />
        </template>
      );

      await click(".background-trigger");
      await waitForSheetOpen();
      await click(".allowed-layer-button");

      assertSheetOpen(
        assert,
        "clicks in registered external layers are ignored"
      );
      find(".allowed-layer-button").focus();
      assert.dom(".allowed-layer-button").isFocused();

      showLayer.value = false;
      await settled();
      assert
        .dom(".sheet-focus-target")
        .isFocused("removing the layer returns focus");
    });

    test("an inert sheet excludes its Root content from interaction", async function (assert) {
      await render(
        <template><FocusSheet @defaultPresented={{true}} /></template>
      );
      await waitForSheetOpen();

      const trigger = find(".background-trigger");
      assert.true(
        Boolean(trigger.closest("[inert]")),
        "the non-portaled Root content is outside the inert boundary"
      );

      trigger.focus();

      assert
        .dom(".sheet-focus-target")
        .isFocused("the inert trigger cannot take focus from the sheet");
    });

    test("focus containment restores focus and cycles through allowed roots", async function (assert) {
      const originalBodyTabIndex = document.body.getAttribute("tabindex");

      try {
        await render(
          <template>
            <AllowedLayer />
            <FocusSheet @defaultPresented={{true}} />
          </template>
        );

        await waitForSheetOpen();
        await waitFor("[data-d-sheet~='focus-guard']");
        await settled();

        document.body.tabIndex = -1;
        document.body.focus();

        assert
          .dom(".sheet-focus-target")
          .isFocused("programmatic focus outside returns to the sheet");

        const view = find("[data-d-sheet~='view']");
        assert
          .dom("[data-d-sheet~='secondary-scroll-trap']", view)
          .hasAttribute(
            "tabindex",
            "-1",
            "Tab skips the empty scroll container"
          );
        view.nextElementSibling.focus();

        assert
          .dom(".allowed-layer-button")
          .isFocused("Tab past the sheet enters the allowed layer");

        find(".allowed-layer").previousElementSibling.focus();

        assert
          .dom(".sheet-focus-target")
          .isFocused("Shift+Tab before the allowed layer returns to the sheet");
      } finally {
        if (originalBodyTabIndex === null) {
          document.body.removeAttribute("tabindex");
        } else {
          document.body.setAttribute("tabindex", originalBodyTabIndex);
        }
      }
    });

    test("detects body layers added after an inert sheet", async function (assert) {
      await render(
        <template><FocusSheet @defaultPresented={{true}} /></template>
      );
      await waitForSheetOpen();

      const externalLayer = document.createElement("div");
      const externalButton = document.createElement("button");
      externalButton.type = "button";
      externalButton.textContent = "Layer";
      externalLayer.append(externalButton);
      document.body.append(externalLayer);

      try {
        await settled();
        await waitUntil(() => !externalLayer.inert, { timeout: 3000 });

        await click(externalButton);

        assertSheetOpen(assert, "clicks in detected body layers are ignored");
      } finally {
        externalLayer.remove();
      }
    });
  }
);
