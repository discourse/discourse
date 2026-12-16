import { tracked } from "@glimmer/tracking";
import { focus, render, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";
import { DSelect } from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { enableVirtualization } from "discourse/ui-kit/-internals/windowing/virtualizer";
import DSelectTimezone from "discourse/ui-kit/select/recipes/timezones/d-select-timezone";
import { i18n } from "discourse-i18n";

/** The text of every group heading in the open list, in order. */
function headings() {
  return [...document.querySelectorAll(".d-select__group-header")].map(
    (header) => header.textContent.trim()
  );
}

/** Scrolls the open list to its end, so the windowed list draws its last rows. */
async function scrollToEnd() {
  const list = [
    ...document.querySelectorAll(".d-select__panel, .d-select__panel *"),
  ].find((element) => element.scrollHeight > element.clientHeight + 1);
  list.scrollTop = list.scrollHeight;
  await triggerEvent(list, "scroll");
}

module(
  "Integration | ui-kit | select | recipes | DSelectTimezone",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      // The list has hundreds of rows, so it is windowed here as it is in use.
      enableVirtualization();
      this.clock = fakeTime("2026-11-24T18:00:00Z", "UTC", true);
      sinon.stub(moment.tz, "guess").returns("Europe/Lisbon");
    });

    hooks.afterEach(function () {
      this.clock.restore();
    });

    test("time zones: names a zone by its city and country, with its time and offset", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();
      await select.search("sao paulo");
      const saoPaulo = select.optionElement("America/Sao_Paulo");

      assert.dSelect().hasOptions(["America/Sao_Paulo"]);
      assert.dom(saoPaulo).includesText("Sao Paulo, Brazil");
      assert
        .dom(".d-select-timezone__time", saoPaulo)
        .hasText("3:00 PM", "the zone's current time");
      assert.dom(".d-select-timezone__offset", saoPaulo).hasText("GMT-3");
      assert
        .dom(".d-select__option-description", saoPaulo)
        .hasText("Brasilia Standard Time", "the zone's common name");
    });

    test("time zones: marks a zone that is already tomorrow or still yesterday", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();

      await select.search("auckland");
      const auckland = select.optionElement("Pacific/Auckland");
      assert
        .dom(".d-select-timezone__day", auckland)
        .hasText("Tomorrow", "7:00 AM the next day, seen from Lisbon");

      await select.search("honolulu");
      let honolulu = select.optionElement("Pacific/Honolulu");
      assert
        .dom(".d-select-timezone__day", honolulu)
        .doesNotExist("8:00 AM the same day");
      await select.close();

      this.clock.tick(8 * 60 * 60 * 1000);
      await select.open();
      await select.search("honolulu");
      honolulu = select.optionElement("Pacific/Honolulu");

      assert
        .dom(".d-select-timezone__day", honolulu)
        .hasText("Yesterday", "4:00 PM the day before Lisbon's 2:00 AM");
    });

    test("time zones: @showCurrentTime={{false}} leaves out the time and the day", async function (assert) {
      await render(
        <template><DSelectTimezone @showCurrentTime={{false}} /></template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("auckland");
      const auckland = select.optionElement("Pacific/Auckland");

      assert
        .dom(".d-select-timezone__time", auckland)
        .doesNotExist("no current time");
      assert
        .dom(".d-select-timezone__day", auckland)
        .doesNotExist("no day, which is relative to the current time");
      assert
        .dom(".d-select-timezone__offset", auckland)
        .hasText("GMT+13", "the offset stays");
    });

    test("time zones: offers each zone once, under its modern name", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();

      await select.search("kolkata");
      assert
        .dSelect()
        .hasOptions(["Asia/Kolkata"], "not also its old name, Asia/Calcutta");

      await select.search("ist +5:30");
      assert
        .dSelect()
        .hasNoOption("IST", "a bare abbreviation names no single zone");
    });

    test("time zones: groups zones by region, starting with the device's", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();

      assert.deepEqual(headings().slice(0, 2), [
        "Your device's time zone",
        "Europe",
      ]);
      assert.deepEqual(
        select
          .options()
          .slice(0, 3)
          .map((option) => option.value),
        ["Europe/Lisbon", "Europe/Amsterdam", "Europe/Andorra"],
        "the device's zone, then the device's region by city"
      );

      await select.search("spain");
      assert.deepEqual(
        headings(),
        ["Europe", "Africa", "Americas", "Atlantic Ocean"],
        "the device's region, then the others by name"
      );
    });

    test("time zones: lists the device's zone like any other when it isn't suggested", async function (assert) {
      await render(
        <template><DSelectTimezone @suggestDevice={{false}} /></template>
      );
      const select = new DSelect();
      await select.open();

      await select.search("spain");
      assert.deepEqual(
        headings(),
        ["Africa", "Americas", "Atlantic Ocean", "Europe"],
        "neither the device's zone nor its region comes first"
      );

      await select.search("lisbon");

      assert.dSelect().hasOptions(["Europe/Lisbon"]);
      assert.deepEqual(headings(), ["Europe"], "it can still be found");
    });

    test("time zones: lists UTC last, under its own heading", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();
      await scrollToEnd();

      assert.strictEqual(select.options().at(-1).value, "UTC");
      assert.strictEqual(headings().at(-1), "UTC");
      assert
        .dom(select.optionElement("UTC"))
        .includesText("Coordinated Universal Time", "UTC is named in full");
    });

    test("time zones: leaves the device's zone in its region when it is held", async function (assert) {
      await render(
        <template><DSelectTimezone @value="Europe/Lisbon" /></template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("lisbon");

      assert.dSelect().hasOptions(["Europe/Lisbon"]);
      assert.deepEqual(
        headings(),
        ["Europe"],
        "no shortcut to the zone already held"
      );
    });

    test("time zones: searches cities, countries, zone names and offsets", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();

      await select.search("são");
      assert.dSelect().hasOption("America/Sao_Paulo", "accents fold");

      await select.search("portugal");
      assert
        .dSelect()
        .hasOptions(
          ["Europe/Lisbon", "Atlantic/Azores", "Atlantic/Madeira"],
          "a country finds every zone in it"
        );

      await select.search("brasilia");
      assert.dSelect().hasOption("America/Sao_Paulo", "a zone name");

      await select.search("America/Sao_Paulo");
      assert
        .dSelect()
        .hasOptions(["America/Sao_Paulo"], "the name it is stored by");

      await select.search("+5:30");
      assert
        .dSelect()
        .hasOptions(["Asia/Colombo", "Asia/Kolkata"], "an offset");

      await select.search("utc");
      assert
        .dSelect()
        .hasOptions(["UTC"], "UTC alone, not every offset spelt with it");

      await select.search("gmt");
      assert.dSelect().hasOptions(["UTC"], "GMT, as many call UTC");

      await select.search("utc+5:45");
      assert
        .dSelect()
        .hasOptions(["Asia/Kathmandu"], "an offset spelt with UTC");
    });

    test("time zones: narrows by offset while it is still being typed", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();

      await select.search("utc+");
      assert.dSelect().hasOption("Europe/Lisbon", "GMT+0 is ahead or level");
      await select.search("utc+ paulo");
      assert.dSelect().hasNoOption("America/Sao_Paulo", "GMT-3 is behind");

      await select.search("utc-");
      assert.dSelect().hasOption("America/Adak", "GMT-10 is behind");
      await select.search("utc- lisbon");
      assert.dSelect().hasNoOption("Europe/Lisbon");

      await select.search("utc +5:30");
      assert
        .dSelect()
        .hasOptions(
          ["Asia/Colombo", "Asia/Kolkata"],
          "a space before the sign still reads as one offset"
        );
    });

    test("time zones: finds a zone by the name it shows, or any of its words", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();

      await select.search("Sao Paulo, Brazi");
      assert
        .dSelect()
        .hasOptions(["America/Sao_Paulo"], "the shown name, partly typed");

      await select.search("brazil paulo");
      assert.dSelect().hasOptions(["America/Sao_Paulo"], "words in any order");
    });

    test("time zones: a country finds the zones it shares with others", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();
      await select.search("antigua");
      const puertoRico = select.optionElement("America/Puerto_Rico");

      assert
        .dSelect()
        .hasOptions(
          ["America/Antigua", "America/Puerto_Rico"],
          "Puerto Rico's zone also serves Antigua"
        );
      assert
        .dom(".d-select-timezone__place", puertoRico)
        .hasText(
          "Puerto Rico",
          "named for its own country, which is also its city's name"
        );
    });

    test("time zones: names a zone that serves several countries by its own", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();

      await select.search("paris");
      assert
        .dom(".d-select-timezone__place", select.optionElement("Europe/Paris"))
        .hasText("Paris, France", "not left bare because Monaco shares it");

      await select.search("tokyo");
      assert
        .dom(".d-select-timezone__place", select.optionElement("Asia/Tokyo"))
        .hasText("Tokyo, Japan");
    });

    test("time zones: a held name the list doesn't offer still shows", async function (assert) {
      await render(
        <template><DSelectTimezone @value="Asia/Calcutta" /></template>
      );

      assert
        .dom(".d-select")
        .hasAttribute(
          "data-name",
          /^Calcutta\b/,
          "by its own city; whether a country follows depends on the browser's data"
        );
    });

    test("time zones: hands back the picked zone's name", async function (assert) {
      const value = tracked("UTC");
      const changes = [];
      const onChange = (zone) => {
        changes.push(zone);
        value.value = zone;
      };

      await render(
        <template>
          <DSelectTimezone @onChange={{onChange}} @value={{value.value}} />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.search("lisbon");
      await select.select("Europe/Lisbon");

      assert.deepEqual(changes, ["Europe/Lisbon"]);
      assert.dSelect().hasName("Lisbon, Portugal");
    });

    test("time zones: holds several zones, up to a maximum", async function (assert) {
      const value = tracked(["America/Sao_Paulo"]);
      const onChange = (zones) => (value.value = zones);

      await render(
        <template>
          <DSelectTimezone
            @maximum={{2}}
            @multiple={{true}}
            @onChange={{onChange}}
            @value={{value.value}}
          />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.select("Europe/Lisbon");

      assert.deepEqual(value.value, ["America/Sao_Paulo", "Europe/Lisbon"]);
      assert.deepEqual(
        select.chips().map((chip) => chip.label),
        ["Sao Paulo, Brazil", "Lisbon, Portugal"],
        "a chip names its zone"
      );
      assert.strictEqual(
        headings()[0],
        i18n("timezone_input.device"),
        "the device's zone stays first once picked, so the open list doesn't move"
      );

      await select.search("tokyo");
      assert
        .dSelect(select)
        .hasDisabledOption("Asia/Tokyo", "the limit is reached");

      await select.remove("America/Sao_Paulo");
      await select.remove("Europe/Lisbon");
      assert.deepEqual(value.value, []);
    });

    test("time zones: the times are current each time the list opens", async function (assert) {
      await render(<template><DSelectTimezone /></template>);
      const select = new DSelect();
      await select.open();
      await select.search("sao paulo");
      let saoPaulo = select.optionElement("America/Sao_Paulo");
      assert.dom(saoPaulo).includesText("3:00 PM");
      await select.close();

      this.clock.tick(60 * 60 * 1000);
      await select.open();
      await select.search("sao paulo");
      saoPaulo = select.optionElement("America/Sao_Paulo");

      assert.dom(saoPaulo).includesText("4:00 PM");
    });

    test("time zones: names the field", async function (assert) {
      await render(<template><DSelectTimezone /></template>);

      assert.dom(new DSelect().combobox()).hasAria("label", "Time zone");
    });

    test("time zones: the closed field shows the held zone's offset", async function (assert) {
      await render(
        <template><DSelectTimezone @value="America/Sao_Paulo" /></template>
      );

      assert.dSelect().hasName("Sao Paulo, Brazil");
      assert.dom(".d-select .d-select-timezone__offset").hasText("GMT-3");
    });

    test("time zones: a click into the field selects the held name, so typing replaces it", async function (assert) {
      await render(
        <template><DSelectTimezone @value="America/Sao_Paulo" /></template>
      );
      // A press flags itself on pointerdown, before the focus it causes.
      const input = new DSelect().searchField();
      await triggerEvent(input, "pointerdown");
      await focus(input);

      assert.strictEqual(input.value, "Sao Paulo, Brazil");
      assert.deepEqual(
        [input.selectionStart, input.selectionEnd],
        [0, input.value.length],
        "the whole name is selected"
      );
    });
  }
);
