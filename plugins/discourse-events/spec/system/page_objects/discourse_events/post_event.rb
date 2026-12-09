# frozen_string_literal: true

module PageObjects
  module Pages
    module DiscourseEvents
      class PostEvent < PageObjects::Pages::Base
        TRIGGER_MENU_SELECTOR = ".discourse-post-event-more-menu-trigger"
        POPUP_SELECTOR = "[data-identifier='post-event-menu']"

        STATUS_BUTTONS = {
          going: ".going-button",
          interested: ".interested-button",
          not_going: ".not-going-button",
        }.freeze

        def open_more_menu
          try_until_success do
            locator("#{TRIGGER_MENU_SELECTOR}:not(.--saving)").click
            yield if block_given?
          end
          self
        end

        def going
          locator(".going-button").click
          self
        end

        def has_calendar_prompt?
          has_css?(
            ".event-calendar-prompt",
            text: I18n.t("js.discourse_events.calendar_prompt.title"),
          ) &&
            has_css?(
              ".event-calendar-prompt__actions button",
              text: I18n.t("js.discourse_post_event.add_to_calendar"),
            )
        end

        def has_no_calendar_prompt?
          has_no_css?(".event-calendar-prompt")
        end

        def dismiss_calendar_prompt
          find(".event-calendar-prompt__dismiss").click
          self
        end

        def not_going
          locator(".not-going-button").click
          self
        end

        def has_going_menu?
          has_css?(".discourse-post-event-going-menu-trigger")
        end

        def has_no_going_menu?
          has_no_css?(".discourse-post-event-going-menu-trigger")
        end

        def has_going_button?
          has_css?(".going-button")
        end

        def has_going_status?
          has_css?(".event-status.status-going")
        end

        def has_selected_status?(status)
          has_css?(status_button_selector(status, selected_status_class(status)))
        end

        def has_no_selected_status?(status)
          has_no_css?(status_button_selector(status, selected_status_class(status)))
        end

        def has_pressed_status?(status, pressed: true)
          has_css?(status_button_selector(status, "[aria-pressed='#{pressed}']"))
        end

        def has_going_count?(count)
          has_css?(
            ".event-occurrences__attendance",
            text: I18n.t("js.discourse_post_event.models.invitee.status.going_count", count:),
          )
        end

        def open_invitees_modal
          find(".event-occurrences__attendance button").click
          self
        end

        def open_series_invitees
          open_more_menu { locator(".show-all-participants button").click }
          self
        end

        def has_invitee_avatar?(username)
          has_css?(".event-occurrences__attendance [data-user-card='#{username}']")
        end

        def has_hosts?(hosts, cohosted: false)
          host_label = cohosted ? "co_hosted_by" : "hosted_by"

          has_css?(".event-hosts", text: I18n.t("js.discourse_post_event.#{host_label}")) &&
            hosts.all? { |host| has_host?(host) }
        end

        # Hosts collapse into a menu once their row would wrap, so a host may
        # only be visible after opening it. Only positive waits are used here,
        # since CI fails a spec that lets a negative check run out its wait.
        def has_host?(host)
          name = host.name.presence || host.username
          inline = ".event-host [data-user-card='#{host.username}']"

          return false unless has_css?("#{inline}, .event-hosts__toggle")
          return true if has_css?(inline, text: name, wait: 0)

          find(".event-hosts__toggle").click unless has_css?(".event-hosts-menu", wait: 0)
          has_css?(".event-hosts-menu__host[data-user-card='#{host.username}']", text: name)
        end

        def has_creator_host?(user)
          has_css?(".created-by", text: I18n.t("js.discourse_post_event.created_and_hosted_by")) &&
            has_css?(".event-creator [data-user-card='#{user.username}']") &&
            has_no_css?(".event-hosts")
        end

        def has_no_invitee_avatar?(username)
          has_no_css?(".event-occurrences__attendance [data-user-card='#{username}']")
        end

        def has_popup_title?(title)
          has_css?("#{POPUP_SELECTOR} .event-info .name a", text: title, exact_text: true)
        end

        def has_popup_dates?(text)
          has_css?("#{POPUP_SELECTOR} .event__section.event-dates", text:)
        end

        def close_popup
          locator("#{POPUP_SELECTOR} .discourse-post-event-close").click
          expect(page).to have_no_css(POPUP_SELECTOR, visible: :all)
          self
        end

        def open_going_menu
          locator(".discourse-post-event-going-menu-trigger").click
          assert_selector(".discourse-post-event-going-menu-content")
          self
        end

        def leave_recurring_event
          open_going_menu
          locator(".discourse-post-event-going-menu-content .going-leave").click
          self
        end

        def select_occurrence(position)
          toggle = find(".event-occurrences-picker__toggle")
          toggle.click if toggle["aria-expanded"] == "false"
          find(".event-occurrences__date:nth-child(#{position})").click
          self
        end

        def going_this_event
          open_going_menu
          locator(".discourse-post-event-going-menu-content .going-once").click
          self
        end

        def going_all_following
          open_going_menu
          locator(".discourse-post-event-going-menu-content .going-all").click
          self
        end

        def open_bulk_invite_modal
          open_more_menu { locator(".dropdown-menu__item.bulk-invite").click }
          self
        end

        def follow_title_link
          find(".event-info .name a").click
        end

        def open_invite_user_or_group_modal
          open_more_menu { locator(".dropdown-menu__item.invite-user-or-group").click }
          self
        end

        def has_location?(text)
          has_css?(".event-location", text:)
        end

        def has_description?(text)
          has_css?(".event-description", text:)
        end

        def has_no_description?
          has_no_css?(".event-description")
        end

        def has_description_toggle?
          has_css?(".event-description__toggle")
        end

        def has_no_description_toggle?
          has_no_css?(".event-description__toggle")
        end

        def click_description_toggle
          locator(".event-description__toggle").click
          self
        end

        def has_description_clamped?
          has_css?(".event-description.is-clamped:not(.is-expanded)")
        end

        def has_description_expanded?
          has_css?(".event-description.is-clamped.is-expanded")
        end

        def close
          has_css?(".discourse-post-event .status-and-creators .status:not(.closed)")
          open_more_menu { locator(".close-event").click }
          locator("#dialog-holder .btn-primary").click
          has_css?(".discourse-post-event .status-and-creators .status.closed")
          has_no_css?("#{TRIGGER_MENU_SELECTOR}.--saving")
          self
        end

        def open
          has_css?(".discourse-post-event .status-and-creators .status.closed")
          open_more_menu { locator(".open-event").click }
          locator("#dialog-holder .btn-primary").click
          has_css?(".discourse-post-event .status-and-creators .status:not(.closed)")
          has_no_css?("#{TRIGGER_MENU_SELECTOR}.--saving")
          self
        end

        def add_to_calendar(occurrence: false)
          selector = occurrence ? ".add-occurrence-to-calendar" : ".add-to-calendar"
          open_more_menu { locator("#{selector} .btn").click }
          self
        end

        def edit
          open_more_menu { locator(".edit-event").click }
        end

        private

        def selected_status_class(status)
          status.to_sym == :going ? ".btn-success" : ".btn-primary"
        end

        def status_button_selector(status, state)
          button = ".event-status #{STATUS_BUTTONS.fetch(status)}"
          "#{button}#{state}, #{button} #{state}"
        end
      end
    end
  end
end
