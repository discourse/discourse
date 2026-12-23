import { click, fillIn, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { enableVirtualization } from "discourse/ui-kit/-internals/windowing/virtualizer";
import { i18n } from "discourse-i18n";

acceptance("composer", function (needs) {
  needs.user();
  needs.settings({
    discourse_local_dates_enabled: true,
    discourse_local_dates_default_formats: "LLL|LTS|LL|LLLL",
  });

  test("composer bbcode", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const categoryChooser = selectKit(".category-chooser");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(2);

    await fillIn(
      ".d-editor-input",
      '[date=2017-10-23 time=01:30:00 displayedTimezone="America/Chicago" format="LLLL" calendar="off" recurring="1.weeks" timezone=" Asia/Calcutta" timezones="Europe/Paris|America/Los_Angeles"]'
    );

    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .hasAttribute("data-date", "2017-10-23", "has the correct date");
    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .hasAttribute("data-time", "01:30:00", "has the correct time");
    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .hasAttribute(
        "data-displayed-timezone",
        "America/Chicago",
        "has the correct displayed timezone"
      );
    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .hasAttribute("data-format", "LLLL", "has the correct format");
    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .hasAttribute(
        "data-timezones",
        "Europe/Paris|America/Los_Angeles",
        "has the correct timezones"
      );
    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .hasAttribute("data-recurring", "1.weeks", "has the correct recurring");
    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .hasAttribute(
        "data-timezone",
        "Asia/Calcutta",
        "has the correct timezone"
      );

    await fillIn(
      ".d-editor-input",
      '[date=2017-10-24 format="LL" timezone="Asia/Calcutta" timezones="Europe/Paris|America/Los_Angeles"]'
    );

    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .hasAttribute("data-date", "2017-10-24", "has the correct date");
    assert
      .dom(".d-editor-preview .discourse-local-date.cooked-date")
      .doesNotHaveAttribute("data-time", "doesn’t have time");
  });

  test("date modal", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const categoryChooser = selectKit(".category-chooser");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(2);
    await click(".toolbar-menu__options-trigger");
    await click("[data-name='local-dates']");

    const timezoneChooser = selectKit(".timezone-input");
    await timezoneChooser.expand();
    await timezoneChooser.selectRowByValue("Asia/Macau");

    assert
      .dom(".preview .discourse-local-date")
      .includesText("Macau", "outputs a preview date in selected timezone");
  });

  test("date modal - controls", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const categoryChooser = selectKit(".category-chooser");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(2);
    await click(".toolbar-menu__options-trigger");
    await click("[data-name='local-dates']");

    await click('.pika-table td[data-day="5"] > .pika-button');

    assert
      .dom("#from-date-time")
      .includesText("5,", "selected FROM date works");

    await click(".date-time-control.to .date-time");

    assert
      .dom(".pika-table .is-disabled")
      .exists({ count: 4 }, "date just before selected FROM date is disabled");

    await click('.pika-table td[data-day="10"] > .pika-button');

    assert
      .dom(".date-time-control.to button")
      .includesText("10,", "selected TO date works");

    assert
      .dom(".pika-table .is-selected")
      .hasText("10", "selected date is the 10th");

    await click(".delete-to-date");

    assert
      .dom(".date-time-control.to.is-selected")
      .doesNotExist("deleting selected TO date works");

    await click(".advanced-mode-btn");

    assert.dom("input.format-input").hasValue("");
    await click("ul.formats a.moment-format");
    assert.dom("input.format-input").hasValue("LLL");
  });

  test("composer insert current time shortcut", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click("#topic-footer-buttons .btn.create");
    await fillIn(".d-editor-input", "and the time now is: ");

    await triggerKeyEvent(".d-editor-input", "keydown", ".", {
      ...metaModifier,
      shiftKey: true,
    });

    const date = moment().format("YYYY-MM-DD");

    assert
      .dom("#reply-control .d-editor-input")
      .hasValue(
        new RegExp(`and the time now is: \\[date=${date}`),
        "it adds the current date"
      );
  });

  test("date modal - selecting format preserves it in output", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const categoryChooser = selectKit(".category-chooser");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(2);
    await click(".toolbar-menu__options-trigger");
    await click("[data-name='local-dates']");

    await click(".advanced-mode-btn");

    // Select LTS format (time-only format) - second item in the list
    await click("ul.formats li.format:nth-child(2) a.moment-format");
    assert.dom("input.format-input").hasValue("LTS");

    // Insert the date
    await click(".discourse-local-dates-create-modal .btn-primary");

    // Verify the format is preserved in the output (not changed to LL)
    assert
      .dom(".d-editor-input")
      .hasValue(/format=LTS/, "preserves LTS format in output");
  });

  test("date modal - chosen extra timezones are written into the inserted markup", async function (assert) {
    await visit("/");
    await click("#create-topic");
    const categoryChooser = selectKit(".category-chooser");
    await categoryChooser.expand();
    await categoryChooser.selectRowByValue(2);
    await click(".toolbar-menu__options-trigger");
    await click("[data-name='local-dates']");

    await click(".advanced-mode-btn");

    const timezonesInput = selectKit(".timezones-input");
    await timezonesInput.expand();
    await timezonesInput.fillInFilter("Europe/Paris");
    await timezonesInput.selectRowByValue("Europe/Paris");
    if (!timezonesInput.isExpanded()) {
      await timezonesInput.expand();
    }
    await timezonesInput.fillInFilter("America/Los_Angeles");
    await timezonesInput.selectRowByValue("America/Los_Angeles");

    await click(".discourse-local-dates-create-modal .btn-primary");

    assert
      .dom(".d-editor-input")
      .hasValue(
        / timezones=Europe\/Paris\|America\/Los_Angeles\]/,
        "inserts both chosen timezones in selection order"
      );
  });
});

acceptance(
  "composer - date modal with the new select controls",
  function (needs) {
    needs.user();
    needs.hooks.beforeEach(() => {
      // The time zone list has hundreds of rows, so it is windowed here as it is in use.
      enableVirtualization();
    });
    needs.settings({
      discourse_local_dates_enabled: true,
      discourse_local_dates_default_formats: "LLL|LTS|LL|LLLL",
      enable_new_select_controls: true,
    });

    test("picks the time zone with the new select", async function (assert) {
      await visit("/");
      await click("#create-topic");
      await click(".toolbar-menu__options-trigger");
      await click("[data-name='local-dates']");

      const select = dSelect(
        "[data-identifier='local-dates-timezone'][data-trigger]"
      );
      await select.search("macau");
      await select.select("Asia/Macau");

      assert
        .dom(".preview .discourse-local-date")
        .includesText("Macau", "outputs a preview date in selected timezone");
    });

    test("writes the recurrence and the extra time zones into the markup", async function (assert) {
      await visit("/");
      await click("#create-topic");
      // The composer's category chooser is still the legacy control here.
      const categoryChooser = selectKit(".category-chooser");
      await categoryChooser.expand();
      await categoryChooser.selectRowByValue(2);
      await click(".toolbar-menu__options-trigger");
      await click("[data-name='local-dates']");
      await click(".advanced-mode-btn");

      assert.dom(".advanced-options .select-kit").doesNotExist();
      assert
        .dSelect(".recurrence-input")
        .hasLabel(i18n("discourse_local_dates.create.form.recurring_none"));
      assert
        .dom(".recurrence-input")
        .hasAria("labelledby", /local-dates-recurrence-label/);
      assert
        .dom(dSelect(".timezones-input").combobox())
        .hasAria("labelledby", /local-dates-timezones-label/);

      await dSelect(".recurrence-input").select("2.weeks");

      const timezones = dSelect(".timezones-input");
      for (const name of ["Europe/Paris", "America/Los_Angeles"]) {
        await timezones.search(name);
        await timezones.select(name);
      }
      await timezones.close();
      assert
        .dom(".timezones-input [data-value='Europe/Paris']")
        .includesText("Paris, France", "names zones as the main picker does");
      await click(".discourse-local-dates-create-modal .btn-primary");

      assert
        .dom(".d-editor-input")
        .hasValue(
          / timezones=Europe\/Paris\|America\/Los_Angeles recurring=2\.weeks\]/
        );
    });

    test("holds at most five extra time zones", async function (assert) {
      await visit("/");
      await click("#create-topic");
      await click(".toolbar-menu__options-trigger");
      await click("[data-name='local-dates']");
      await click(".advanced-mode-btn");

      const timezones = dSelect(".timezones-input");
      for (const name of [
        "Europe/Paris",
        "Europe/Rome",
        "Europe/Madrid",
        "Europe/Lisbon",
        "Europe/Vienna",
      ]) {
        await timezones.search(name);
        await timezones.select(name);
      }
      await timezones.search("Europe/Berlin");

      assert.dSelect(".timezones-input").hasDisabledOption("Europe/Berlin");
    });
  }
);
