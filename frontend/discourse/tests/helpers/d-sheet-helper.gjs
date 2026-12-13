import { render, waitFor } from "@ember/test-helpers";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";

const VIEW = "[data-d-sheet~='view']";

export function renderSheet(
  Preset,
  { onClosed, onPresentedChange, presented } = {}
) {
  return render(
    <template>
      <Preset
        @onClosed={{onClosed}}
        @onPresentedChange={{onPresentedChange}}
        @presented={{presented.value}}
        as |sheet|
      >
        <sheet.Trigger class="open-sheet">Open</sheet.Trigger>
        <sheet.Content as |content|>
          <p>Content</p>
          <content.Trigger class="dismiss-sheet" @action="dismiss">
            Close
          </content.Trigger>
        </sheet.Content>
      </Preset>
    </template>
  );
}

export async function waitForSheetOpen({ count } = {}) {
  await waitFor(
    `${VIEW}[data-d-sheet~='staging-none']:not([data-d-sheet~='closed'])`,
    { count, timeout: 3000 }
  );
  await settledAfterFrame();
}

export async function assertSheetCollapsed(assert) {
  const view = await waitFor(`${VIEW}[data-d-sheet~='closed']`, {
    timeout: 3000,
  });
  const { width, height } = view.getBoundingClientRect();
  assert.true(width <= 1, "the pending sheet width is collapsed");
  assert.true(height <= 1, "the pending sheet height is collapsed");
}

export function waitForSheetUnmount() {
  return waitFor(VIEW, { count: 0, timeout: 5000 });
}
