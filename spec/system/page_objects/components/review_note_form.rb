# frozen_string_literal: true

module PageObjects
  module Components
    class ReviewNoteForm < PageObjects::Components::Base
      def add_note(note)
        form.fill_in("content", with: note)
        form.submit
      end

      def textarea_resize
        page.evaluate_script(
          "getComputedStyle(document.querySelector('.reviewable-note-form__textarea')).resize",
        )
      end

      def form
        @form ||= PageObjects::Components::FormKit.new(".reviewable-note-form__form")
      end
    end
  end
end
