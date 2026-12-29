import { tracked } from "@glimmer/tracking";
import {
  blur,
  click,
  fillIn,
  render,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import IpAddressList from "discourse/admin/components/ip-address-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { paste } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const INPUT = ".ip-address-list__input";

async function renderEditor(initial = []) {
  const state = tracked(initial);
  const onChange = (next) => (state.value = next);
  await render(
    <template>
      <IpAddressList
        @id="allowed-ips-input"
        @onChange={{onChange}}
        @value={{state.value}}
      />
    </template>
  );
  return state;
}

module("Integration | Component | IpAddressList", function (hooks) {
  setupRenderingTest(hooks);

  test("edits chips by keyboard and returns focus after removal", async function (assert) {
    const state = await renderEditor();
    assert.dom(INPUT).hasAttribute("id", "allowed-ips-input");

    await fillIn(INPUT, "192.0.2.1");
    assert.deepEqual(
      state.value,
      ["192.0.2.1"],
      "Save includes uncommitted input"
    );
    assert.dom(INPUT).hasValue("192.0.2.1", "keeps typed text editable");
    await triggerKeyEvent(INPUT, "keydown", "Enter");
    assert.dom(INPUT).hasValue("", "commits on Enter");
    assert.dom(".ip-address-list__remove").hasAttribute(
      "aria-label",
      i18n("admin.site_settings.ip_address_list.remove_entry", {
        entry: "192.0.2.1",
      })
    );

    await fillIn(INPUT, "198.51.100.0/24");
    await triggerKeyEvent(INPUT, "keydown", ",");
    assert
      .dom(".ip-address-list__item")
      .exists({ count: 2 }, "commits on comma");
    await triggerKeyEvent(INPUT, "keydown", "Backspace");
    assert.deepEqual(state.value, ["192.0.2.1"], "removes the last chip");
    await click(".ip-address-list__remove");
    assert.deepEqual(state.value, [], "can clear the list");
    assert.dom(INPUT).isFocused();
    assert.dom(".ip-address-list__count").hasText("0 / 100");
  });

  test("bulk paste deduplicates existing and pasted ranges without losing new entries", async function (assert) {
    const state = await renderEditor(["192.0.2.0/24", "192.0.2.0/24"]);
    await paste(
      INPUT,
      "198.51.100.0/24, 192.0.2.0/24\n2001:DB8::1|2001:db8::1 bad 10.0.0.1"
    );

    assert.deepEqual(
      state.value,
      ["192.0.2.0/24", "198.51.100.0/24", "2001:DB8::1", "10.0.0.1", "bad"],
      "retains the first new entry even when existing CIDRs were duplicates"
    );
    assert
      .dom(".ip-address-list__item")
      .exists({ count: 4 }, "commits only valid addresses");
    assert.dom(INPUT).hasValue("bad", "leaves invalid input editable");
  });

  test("shows inline validation identifying the offending entry including default token", async function (assert) {
    const state = await renderEditor(["192.0.2.1"]);

    await fillIn(INPUT, "default");
    await blur(INPUT);

    assert.deepEqual(
      state.value,
      ["192.0.2.1", "default"],
      "retains offending typed value in @onChange so Save validates it"
    );
    assert.dom(".ip-address-list__error").includesText(
      i18n("admin.site_settings.ip_address_list.invalid_entry", {
        entry: "default",
      }),
      "identifies 'default' as invalid"
    );
    assert
      .dom(INPUT)
      .hasAttribute("aria-invalid", "true", "marks input aria-invalid");

    await fillIn(INPUT, "2001:db8::/32");
    await blur(INPUT);

    assert.deepEqual(
      state.value,
      ["192.0.2.1", "2001:db8::/32"],
      "commits valid entry once corrected"
    );
    assert
      .dom(".ip-address-list__error")
      .doesNotExist("clears inline error after correction");
  });

  test("flags over-limit entries past 100", async function (assert) {
    const initial = Array.from({ length: 100 }, (_, i) => `10.0.0.${i}`);
    const state = await renderEditor(initial);

    assert.dom(".ip-address-list__count").hasText("100 / 100");

    await fillIn(INPUT, "10.0.0.100");

    assert.strictEqual(state.value.length, 101, "includes 101st entry");
    assert
      .dom(".ip-address-list__count")
      .hasText("101 / 100")
      .hasClass("--over-limit", "highlights count over limit");
    assert
      .dom(".ip-address-list__error")
      .includesText(
        i18n("admin.site_settings.ip_address_list.too_many", { max: 100 }),
        "displays max entries error"
      );
  });
});
