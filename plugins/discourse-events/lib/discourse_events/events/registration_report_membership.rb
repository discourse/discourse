# frozen_string_literal: true

module DiscourseEvents
  module Events
    module RegistrationReportMembership
      extend ActiveSupport::Concern

      included do
        validate :registration_report_membership_is_managed
        after_create :sync_registration_report_recipients
        after_destroy :sync_registration_report_recipients
      end

      private

      def registration_report_membership_is_managed
        if Registration.report_topic?(topic_id)
          errors.add(:base, I18n.t("event_registration.managed_report_recipients"))
        end
      end

      def sync_registration_report_recipients
        event_posts = Post.with_deleted.where(topic_id:).select(:id)
        # The first report can be created while the source PM membership is changing.
        Event.where(id: event_posts).order(:id).lock.each(&:sync_registration_topic_recipients)
      end
    end
  end
end
