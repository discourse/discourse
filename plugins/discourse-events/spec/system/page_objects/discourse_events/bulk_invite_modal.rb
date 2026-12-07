# frozen_string_literal: true

module PageObjects
  module Pages
    module DiscourseEvents
      class BulkInviteModal < PageObjects::Pages::Base
        def set_invitee_at_row(name, status, row_number)
          dropdown = PageObjects::Components::SelectKit.new(invitee_selector(row_number))
          dropdown.expand
          dropdown.search(name)
          dropdown.select_row_by_value(name)

          dropdown =
            PageObjects::Components::SelectKit.new(
              ".bulk-invite-row:nth-of-type(#{row_number}) .bulk-invite-attendance",
            )
          dropdown.expand
          dropdown.select_row_by_value(status)

          self
        end

        def add_invitee
          find(".add-bulk-invite").click
          self
        end

        def remove_invitee_row(row_number)
          find(".bulk-invite-row:nth-of-type(#{row_number}) .remove-bulk-invite").click
          self
        end

        def send_invites
          find(".send-bulk-invites").click
          self
        end

        def apply_to_following_events
          find(".bulk-invite-recurrence .form-kit__control-checkbox-label").click
          self
        end

        def upload_csv(path)
          find(".csv-bulk-invites input.hidden-upload-field", visible: :all).set(path)
          self
        end

        def closed?
          has_no_css?(".post-event-bulk-invite")
        end

        def has_invitee_rows?(count)
          has_css?(".bulk-invite-row", count:)
        end

        def has_invitee_at_row?(name, row_number)
          has_css?("#{invitee_selector(row_number)} .select-kit-header[data-value='#{name}']")
        end

        def has_empty_invitee_at_row?(row_number)
          has_css?(
            "#{invitee_selector(row_number)} .select-kit-header:is(:not([data-value]), [data-value=''])",
          )
        end

        private

        def invitee_selector(row_number)
          ".bulk-invite-row:nth-of-type(#{row_number}) .email-group-user-chooser"
        end
      end
    end
  end
end
