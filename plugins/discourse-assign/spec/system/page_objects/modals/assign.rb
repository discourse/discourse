# frozen_string_literal: true

module PageObjects
  module Modals
    class Assign < PageObjects::Modals::Base
      def select_suggested_assignee(assignee)
        if new_controls?
          new_assignee_chooser.select(assignee.username)
        else
          assignee_chooser.select_row_by_value(assignee.username)
        end
      end

      def search_for_assignee(assignee)
        assignee = assignee.is_a?(Group) ? assignee.name : assignee.username
        if new_controls?
          new_assignee_chooser.search(assignee)
          new_assignee_chooser.select(assignee)
        else
          assignee_chooser.search(assignee)
          assignee_chooser.select_row_by_value(assignee)
        end
      end

      def select_assignee_with_keyboard(assignee)
        assignee = assignee.is_a?(Group) ? assignee.name : assignee.username
        input = find(new_controls? ? "#assignee-chooser" : ".control-group input")
        input.fill_in(with: assignee)
        # Enter picks the active row, so wait until the search makes it this assignee.
        if new_controls?
          new_assignee_chooser.has_active_option?(assignee) ||
            raise(Capybara::ExpectationNotMet, "#{assignee} never became the active option")
        else
          find("li[data-value='#{assignee}'].is-highlighted")
        end
        input.send_keys(:enter)
      end

      def status=(status)
        if new_controls?
          PageObjects::Components::UiKit::DSelect.at("#assign-status").select(status)
        else
          find("#assign-status").click
          find("[data-value='#{status}']").click
        end
      end

      def note=(note)
        find("#assign-modal-note").fill_in(with: note)
      end

      def confirm
        find(".d-modal__footer .btn-primary").click
      end

      def edit_topic_note(user, note)
        within(".topic-assignments-editor__row", text: user.username) do
          find("textarea").fill_in(with: note)
        end
      end

      def has_topic_assignees?(*users)
        users.all? { |user| has_css?(".topic-assignments-editor__row", text: user.username) }
      end

      private

      def new_controls?
        find("#assignee-chooser").matches_css?("[role='combobox']", wait: 0)
      end

      def new_assignee_chooser
        PageObjects::Components::UiKit::DSelect.at("#assignee-chooser")
      end

      def assignee_chooser
        @assignee_chooser ||= PageObjects::Components::SelectKit.new("#assignee-chooser")
      end
    end
  end
end
