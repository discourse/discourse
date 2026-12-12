import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { isEmpty } from "@ember/utils";
import { modifier } from "ember-modifier";
import AdvancedModeToggle from "discourse/components/advanced-mode-toggle";
import helperFn from "discourse/helpers/helper-fn";
import discourseDebounce from "discourse/lib/debounce";
import { INPUT_DELAY } from "discourse/lib/environment";
import { applyLocalDates } from "discourse/lib/local-dates";
import { deepEqual } from "discourse/lib/object";
import { cook } from "discourse/lib/text";
import ComboBox from "discourse/select-kit/components/combo-box";
import MultiSelect from "discourse/select-kit/components/multi-select";
import TimezoneInput from "discourse/select-kit/components/timezone-input";
import DButton from "discourse/ui-kit/d-button";
import DCalendarDateTimeInput from "discourse/ui-kit/d-calendar-date-time-input";
import DModal from "discourse/ui-kit/d-modal";
import DTextField from "discourse/ui-kit/d-text-field";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectTimezone from "discourse/ui-kit/select/recipes/timezones/d-select-timezone";
import { i18n } from "discourse-i18n";
import generateDateMarkup from "discourse/plugins/discourse-local-dates/lib/local-date-markup-generator";

const DATE_FORMAT = "YYYY-MM-DD";

export default class LocalDatesCreate extends Component {
  @service currentUser;
  @service site;
  @service siteSettings;

  @tracked advancedMode = false;
  @tracked currentPreview;
  @tracked date = moment().format(DATE_FORMAT);
  @tracked format = null;
  @tracked fromSelected = true;
  @tracked minDate = null;
  @tracked recurring = null;
  @tracked time = null;
  @tracked timezone = this.currentUserTimezone;
  @tracked timezones = [];
  @tracked toDate = null;
  @tracked toSelected = false;
  @tracked toTime = null;
  countdown = null;
  displayedTimezone = null;
  formats = (this.siteSettings.discourse_local_dates_default_formats || "")
    .split("|")
    .filter((f) => f);
  timeFormat = "HH:mm:ss";
  dateFormat = DATE_FORMAT;
  dateTimeFormat = "YYYY-MM-DD HH:mm:ss";

  cookPreview = helperFn(() => {
    if (this.markup) {
      discourseDebounce(this, this.#renderPreview, INPUT_DELAY);
    }
  });

  applyPreviewDates = modifier((element) => {
    if (this.currentPreview) {
      applyLocalDates(
        element.querySelectorAll(".discourse-local-date"),
        this.siteSettings
      );
    }
  });

  constructor() {
    super(...arguments);

    const { initialValues } = this.args.model;

    if (initialValues) {
      Object.assign(this, initialValues);
      // open the advanced pane when the date carries an option only editable there
      this.advancedMode = !!(
        initialValues.format ||
        initialValues.recurring ||
        initialValues.timezones?.length
      );
    }
  }

  get isEditing() {
    return !!this.args.model.initialValues;
  }

  get fromFilled() {
    return !isEmpty(this.date);
  }

  get toFilled() {
    return !isEmpty(this.toDate);
  }

  get timezoneIsDifferentFromUserTimezone() {
    return !deepEqual(this.currentUserTimezone, this.options.timezone);
  }

  get isRange() {
    return this.date && (this.toDate || this.toTime);
  }

  get isValid() {
    const { from: fromConfig, to: toConfig } = this.computedConfig;
    if (!fromConfig.dateTime || !fromConfig.dateTime.isValid()) {
      return false;
    }

    if (this.isRange) {
      if (
        !toConfig.dateTime ||
        !toConfig.dateTime.isValid() ||
        toConfig.dateTime.diff(fromConfig.dateTime) < 0
      ) {
        return false;
      }
    }

    return true;
  }

  get fromConfig() {
    const date = this.date;
    let time = this.time;
    const isRange = this.isRange;
    const options = this.options;
    const timeInferred = time ? false : true;

    let dateTime;
    if (!timeInferred) {
      dateTime = moment.tz(`${date} ${time}`, options.timezone);
    } else {
      dateTime = moment.tz(date, options.timezone);
    }

    if (!timeInferred) {
      time = dateTime.format(this.timeFormat);
    }

    let format = options.format;
    if (timeInferred && (format === "LLL" || format === "LLLL")) {
      format = "LL";
    }

    return {
      date: dateTime.format(this.dateFormat),
      time,
      dateTime,
      format,
      range: isRange ? "start" : false,
    };
  }

  get toConfig() {
    let date = this.toDate;
    let time = this.toTime;
    const isRange = this.isRange;
    const options = this.options;
    const timeInferred = time ? false : true;

    if (time && !date) {
      date = moment().format(this.dateFormat);
    }

    let dateTime;
    if (!timeInferred) {
      dateTime = moment.tz(`${date} ${time}`, options.timezone);
    } else {
      dateTime = moment.tz(date, options.timezone).endOf("day");
    }

    if (!timeInferred) {
      time = dateTime.format(this.timeFormat);
    }

    let format = options.format;
    if (timeInferred && (format === "LLL" || format === "LLLL")) {
      format = "LL";
    }

    return {
      date: dateTime.format(this.dateFormat),
      time,
      dateTime,
      format,
      range: isRange ? "end" : false,
    };
  }

  get options() {
    return {
      recurring: this.recurring,
      timezones: this.timezones,
      timezone: this.timezone,
      format: this.format,
      // no UI of their own: carried through so editing a date keeps them
      countdown: this.countdown,
      displayedTimezone: this.displayedTimezone,
    };
  }

  get computedConfig() {
    return {
      from: this.fromConfig,
      to: this.toConfig,
      options: this.options,
    };
  }

  get currentUserTimezone() {
    return this.currentUser.user_option.timezone || moment.tz.guess();
  }

  get allTimezones() {
    return moment.tz.names();
  }

  get formattedCurrentUserTimezone() {
    return this.currentUserTimezone
      .replaceAll("_", " ")
      .replace("Etc/", "")
      .replace("/", ", ");
  }

  get previewedFormats() {
    return this.formats.map((format) => {
      return {
        format,
        preview: moment().format(format),
      };
    });
  }

  get recurringOptions() {
    const key = "discourse_local_dates.create.form.recurring";

    return [
      {
        name: i18n(`${key}.every_day`),
        id: "1.days",
      },
      {
        name: i18n(`${key}.every_week`),
        id: "1.weeks",
      },
      {
        name: i18n(`${key}.every_two_weeks`),
        id: "2.weeks",
      },
      {
        name: i18n(`${key}.every_month`),
        id: "1.months",
      },
      {
        name: i18n(`${key}.every_two_months`),
        id: "2.months",
      },
      {
        name: i18n(`${key}.every_three_months`),
        id: "3.months",
      },
      {
        name: i18n(`${key}.every_six_months`),
        id: "6.months",
      },
      {
        name: i18n(`${key}.every_year`),
        id: "1.years",
      },
    ];
  }

  get markup() {
    if (!this.isValid) {
      return;
    }

    const { from, to, options } = this.computedConfig;
    return to.range
      ? generateDateMarkup(from, options, this.isRange, to)
      : generateDateMarkup(from, options, this.isRange);
  }

  get formattedFrom() {
    return this.fromConfig.dateTime.format("LLLL");
  }

  get formattedTo() {
    return this.toConfig.dateTime.isValid()
      ? this.toConfig.dateTime.format("LLLL")
      : i18n("discourse_local_dates.create.form.until");
  }

  get selectedDate() {
    return this.fromSelected ? this.date : this.toDate;
  }

  get selectedTime() {
    return this.fromSelected ? this.time : this.toTime;
  }

  @action
  updateFormat(format, event) {
    event?.preventDefault();
    this.format = format;
  }

  @action
  updateTimezones(timezones) {
    this.timezones = timezones;
  }

  @action
  changeSelectedDate(date) {
    if (this.fromSelected) {
      this.date = date;
    } else {
      this.toDate = date;
    }
  }

  @action
  changeSelectedTime(time) {
    if (this.fromSelected) {
      this.time = time;
    } else {
      this.toTime = time;
    }
  }

  @action
  eraseToDateTime() {
    this.toDate = null;
    this.toTime = null;
    this.focusFrom();
  }

  @action
  focusFrom() {
    this.fromSelected = true;
    this.toSelected = false;
    this.minDate = null;
  }

  @action
  focusTo() {
    this.toSelected = true;
    this.fromSelected = false;
    this.minDate = this.fromConfig.date;
  }

  @action
  toggleAdvancedMode() {
    this.advancedMode = !this.advancedMode;
  }

  @action
  save() {
    const markup = this.markup;

    if (markup) {
      this.args.closeModal();
      this.args.model.insertDate(markup);
    }
  }

  @action
  cancel() {
    this.args.closeModal();
  }

  async #renderPreview() {
    if (this.markup) {
      this.currentPreview = await cook(this.markup);
    }
  }

  <template>
    <DModal
      class="discourse-local-dates-create-modal --large"
      @closeModal={{@closeModal}}
      @title={{if
        this.isEditing
        (i18n "discourse_local_dates.edit")
        (i18n "discourse_local_dates.title")
      }}
    >
      <:body>
        <div class="form">
          {{this.cookPreview}}
          {{#if this.isValid}}
            {{#if this.timezoneIsDifferentFromUserTimezone}}
              <div class="preview alert alert-info" {{this.applyPreviewDates}}>
                {{i18n "discourse_local_dates.create.form.current_timezone"}}
                <b
                >{{this.formattedCurrentUserTimezone}}</b>{{this.currentPreview}}
              </div>
            {{/if}}
          {{else}}
            <div class="validation-error alert alert-error">
              {{i18n "discourse_local_dates.create.form.invalid_date"}}
            </div>
          {{/if}}

          <div class="date-time-configuration">
            <div class="inputs-panel">
              <div
                class="date-time-control from
                  {{if this.fromSelected 'is-selected'}}
                  {{if this.fromFilled 'is-filled'}}"
              >
                {{dIcon "calendar-days"}}
                <DButton
                  autofocus
                  class="date-time"
                  id="from-date-time"
                  @action={{this.focusFrom}}
                  @translatedLabel={{this.formattedFrom}}
                />
              </div>

              <div
                class="date-time-control to
                  {{if this.toSelected 'is-selected'}}
                  {{if this.toFilled 'is-filled'}}"
              >
                {{dIcon "calendar-days"}}
                <DButton
                  class="date-time"
                  @action={{this.focusTo}}
                  @translatedLabel={{this.formattedTo}}
                />
                {{#if this.toFilled}}
                  <DButton
                    class="delete-to-date"
                    @action={{this.eraseToDateTime}}
                    @icon="xmark"
                  />
                {{/if}}
              </div>

              {{#if this.site.desktopView}}
                {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                {{#if this.siteSettings.enable_new_select_controls}}
                  <DSelectTimezone
                    @icon="globe"
                    @identifier="local-dates-timezone"
                    @onChange={{fn (mut this.timezone)}}
                    @showCurrentTime={{false}}
                    @value={{this.timezone}}
                  />
                {{else}}
                  <TimezoneInput
                    @onChange={{fn (mut this.timezone)}}
                    @options={{hash icon="globe"}}
                    @value={{this.timezone}}
                  />
                {{/if}}
              {{/if}}
            </div>

            <div class="picker-panel">
              <DCalendarDateTimeInput
                @date={{this.selectedDate}}
                @dateFormat={{this.dateFormat}}
                @datePickerId="local-date-create-form"
                @minDate={{this.minDate}}
                @onChangeDate={{this.changeSelectedDate}}
                @onChangeTime={{this.changeSelectedTime}}
                @time={{this.selectedTime}}
                @timeFormat={{this.timeFormat}}
              />
            </div>

            {{#if this.site.mobileView}}
              {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
              {{#if this.siteSettings.enable_new_select_controls}}
                <DSelectTimezone
                  @icon="globe"
                  @identifier="local-dates-timezone"
                  @onChange={{fn (mut this.timezone)}}
                  @showCurrentTime={{false}}
                  @value={{this.timezone}}
                />
              {{else}}
                <TimezoneInput
                  @onChange={{fn (mut this.timezone)}}
                  @options={{hash icon="globe"}}
                  @value={{this.timezone}}
                />
              {{/if}}
            {{/if}}
          </div>

          {{#if this.advancedMode}}
            <div class="advanced-options">
              {{#unless this.isRange}}
                <div class="control-group recurrence">
                  <label
                    class="control-label"
                    id="local-dates-recurrence-label"
                  >
                    {{i18n "discourse_local_dates.create.form.recurring_title"}}
                  </label>
                  <p>{{trustHTML
                      (i18n
                        "discourse_local_dates.create.form.recurring_description"
                      )
                    }}</p>
                  <div class="controls">
                    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                    {{#if this.siteSettings.enable_new_select_controls}}
                      <DSelect
                        class="recurrence-input"
                        @ariaLabelledBy="local-dates-recurrence-label"
                        @noneOption={{true}}
                        @onChange={{fn (mut this.recurring)}}
                        @options={{this.recurringOptions}}
                        @texts={{hash
                          noneLabel=(i18n
                            "discourse_local_dates.create.form.recurring_none"
                          )
                        }}
                        @value={{this.recurring}}
                        @variant="static"
                      />
                    {{else}}
                      <ComboBox
                        class="recurrence-input"
                        @content={{this.recurringOptions}}
                        @onChange={{fn (mut this.recurring)}}
                        @options={{hash
                          none="discourse_local_dates.create.form.recurring_none"
                        }}
                        @value={{this.recurring}}
                      />
                    {{/if}}
                  </div>
                </div>
              {{/unless}}

              <div class="control-group timezones">
                <label id="local-dates-timezones-label">
                  {{~i18n "discourse_local_dates.create.form.timezones_title"~}}
                </label>
                <p>{{i18n
                    "discourse_local_dates.create.form.timezones_description"
                  }}</p>
                <div class="controls">
                  {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                  {{#if this.siteSettings.enable_new_select_controls}}
                    <DSelectTimezone
                      class="timezones-input"
                      @ariaLabelledBy="local-dates-timezones-label"
                      @maximum={{5}}
                      @multiple={{true}}
                      @onChange={{this.updateTimezones}}
                      @showCurrentTime={{false}}
                      @value={{this.timezones}}
                    />
                  {{else}}
                    <MultiSelect
                      class="timezones-input"
                      @content={{this.allTimezones}}
                      @nameProperty={{null}}
                      @onChange={{this.updateTimezones}}
                      @options={{hash allowAny=false maximum=5}}
                      @value={{this.timezones}}
                      @valueProperty={{null}}
                    />
                  {{/if}}
                </div>
              </div>

              <div class="control-group format">
                <label>{{i18n
                    "discourse_local_dates.create.form.format_title"
                  }}</label>
                <p>
                  {{i18n
                    "discourse_local_dates.create.form.format_description"
                  }}
                  <a
                    href="https://momentjs.com/docs/#/parsing/string-format/"
                    rel="noopener noreferrer"
                    target="_blank"
                  >
                    {{dIcon "circle-question"}}
                  </a>
                </p>
                <div class="controls">
                  <DTextField class="format-input" @value={{this.format}} />
                </div>
              </div>
              <div class="control-group">
                <ul class="formats">
                  {{#each this.previewedFormats as |previewedFormat|}}
                    <li class="format">
                      <a
                        class="moment-format"
                        href
                        {{on
                          "click"
                          (fn this.updateFormat previewedFormat.format)
                        }}
                      >
                        {{previewedFormat.format}}
                      </a>
                      <span class="previewed-format">
                        {{previewedFormat.preview}}
                      </span>
                    </li>
                  {{/each}}
                </ul>
              </div>
            </div>
          {{/if}}
        </div>
      </:body>

      <:footer>

        {{#if this.isValid}}
          <DButton
            class="btn-primary"
            @action={{this.save}}
            @label={{if
              this.isEditing
              "discourse_local_dates.create.form.save"
              "discourse_local_dates.create.form.insert"
            }}
          />
        {{/if}}

        <DButton
          class="btn-flat"
          @action={{this.cancel}}
          @translatedLabel={{i18n "cancel"}}
        />

        <AdvancedModeToggle
          @active={{this.advancedMode}}
          @onToggle={{this.toggleAdvancedMode}}
        />
      </:footer>
    </DModal>
  </template>
}
