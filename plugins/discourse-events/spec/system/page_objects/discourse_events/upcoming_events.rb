# frozen_string_literal: true

module PageObjects
  module Pages
    module DiscourseEvents
      class UpcomingEvents < PageObjects::Pages::Base
        def visit(prefix = "")
          super("#{prefix}/upcoming-events")
        end

        def next
          find(".fc-next-button").click
        end

        def prev
          find(".fc-prev-button").click
        end

        def today
          find(".fc-today-button").click
        end

        def open_year_view
          find(".fc-listYear-button").click
          expect(page).to have_css(".fc-listYear-view")
        end

        def open_day_view
          find(".fc-timeGridDay-button").click
          expect(page).to have_css(".fc-timeGridDay-view")
        end

        def open_week_view
          find(".fc-timeGridWeek-button").click
          expect(page).to have_css(".fc-timeGridWeek-view")
        end

        def open_month_view
          find(".fc-dayGridMonth-button").click
          expect(page).to have_css(".fc-dayGridMonth-view")
        end

        def open_mine_events
          find(".fc-mineEvents-button").click
        end

        def open_all_events
          find(".fc-allEvents-button").click
        end

        def has_calendar?
          has_css?("#upcoming-events-calendar .fc")
        end

        def has_event?(title)
          has_css?(".fc-event-title", text: title)
        end

        def click_event_on(date)
          locator(".fc-daygrid-day[data-date='#{date}'] .fc-event").first.click
          expect(page).to have_css("[data-identifier='post-event-menu']")
        end

        def has_no_event?(title)
          has_no_css?(".fc-event-title", text: title)
        end

        def has_event_count?(count)
          has_css?(".fc-daygrid-event-harness", count: count)
        end

        def has_content_in_calendar?(text)
          has_css?("#upcoming-events-calendar .fc", text: text)
        end

        def has_event_at_position?(title, row:, col:)
          has_css?(".fc tr:nth-child(#{row}) td:nth-child(#{col}) .fc-event-title", text: title)
        end

        def find_event_by_position(position)
          find(".fc-event:nth-child(#{position})")
        end

        def event_time_text(event_element)
          event_element.find(".fc-list-event-time").text
        end

        def event_title_text(event_element)
          event_element.find(".fc-list-event-title").text
        end

        def current_view_title
          find(".fc-toolbar-title").text
        end

        def has_current_path?(path)
          page.has_current_path?(path)
        end

        def has_content?(text)
          page.has_content?(text)
        end

        def expect_to_be_on_path(path)
          expect(self).to have_current_path(path)
        end

        def expect_content(text)
          expect(self).to have_content(text)
        end

        def expect_event_visible(title)
          expect(self).to have_event(title)
        end

        def expect_event_not_visible(title)
          expect(self).to have_no_event(title)
        end

        def expect_event_count(count)
          expect(self).to have_event_count(count)
        end

        def expect_event_at_position(title, row:, col:)
          expect(self).to have_event_at_position(title, row: row, col: col)
        end

        def find_event_by_title(title)
          find(".fc-event", text: title)
        end

        def has_event_with_time?(title, time, occurrences: 1)
          list_event_links(title, minimum: occurrences)
            .first(occurrences)
            .all? do |link|
              link.ancestor("tr.fc-list-event").has_css?(
                ".fc-list-event-time",
                text: time,
                exact_text: true,
              )
            end
        end

        def open_list_occurrence(title, index: 0)
          list_event_links(title, minimum: index + 1)[index].click
        end

        def get_event_height(title)
          find_event_by_title(title).native.bounding_box["height"]
        end

        def find_all_events_by_title(title)
          all(".fc-event", text: title)
        end

        def has_event_height?(title, expected_height)
          height = get_event_height(title)
          height >= expected_height - 1 && height <= expected_height + 1
        end

        def first_weekday_header_text
          find(".fc-col-header .fc-col-header-cell:nth-child(1) .fc-col-header-cell-cushion").text
        end

        def has_first_column_as_sunday?
          has_css?(".fc-daygrid-body tr td:nth-child(1).fc-day-sun", minimum: 1)
        end

        def has_first_column_as_saturday?
          has_css?(".fc-daygrid-body tr td:nth-child(1).fc-day-sat", minimum: 1)
        end

        def has_first_column_as_monday?
          has_css?(".fc-daygrid-body tr td:nth-child(1).fc-day-mon", minimum: 1)
        end

        def month_title(date)
          calendar_format(date, year: "numeric", month: "long")
        end

        def day_title(date)
          calendar_format(date, year: "numeric", month: "long", day: "numeric")
        end

        def week_title(start_date, end_date)
          calendar_format(
            start_date,
            end_date,
            year: "numeric",
            month: "short",
            day: "numeric",
            separator: " – ",
          )
        end

        def list_time_range(start_time, end_time)
          calendar_format(
            "2000-01-01T#{start_time}",
            "2000-01-01T#{end_time}",
            hour: "numeric",
            minute: "2-digit",
            meridiem: "short",
          )
        end

        private

        # Formats with FullCalendar in the site's locale, the same way the calendar's title and list do.
        def calendar_format(start_value, end_value = nil, **format)
          page.evaluate_async_script(<<~JS, start_value, end_value, format)
            const [start, end, format, done] = arguments;
            const { getCurrentBcp47Locale } = require(
              "discourse/plugins/discourse-events/discourse/lib/calendar-locale"
            );
            require("discourse/lib/load-full-calendar")
              .default()
              .then(({ Calendar, DayGrid }) => {
                const calendar = new Calendar(document.createElement("div"), {
                  locale: getCurrentBcp47Locale(),
                  plugins: [DayGrid],
                  timeZone: "UTC",
                });
                done(
                  end
                    ? calendar.formatRange(start, end, format)
                    : calendar.formatDate(start, format)
                );
              });
          JS
        end

        def list_event_links(title, minimum:)
          all(".fc-list-event-title a", text: title, exact_text: true, minimum:)
        end
      end
    end
  end
end
