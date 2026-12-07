# frozen_string_literal: true

module DiscourseEvents
  module Events
    module RegistrationReportMembership
      extend ActiveSupport::Concern

      included { validate :registration_report_membership_is_managed }

      private

      def registration_report_membership_is_managed
        if Registration.report_topic?(topic_id)
          errors.add(:base, I18n.t("event_registration.managed_report_recipients"))
        end
      end
    end
  end
end
