# frozen_string_literal: true

module Jobs
  class PrepareEventRegistrationExport < ::Jobs::Base
    def execute(args)
      user = User.find_by(id: args[:user_id])
      event = DiscourseEvents::Events::Event.find_by(id: args[:event_id])
      return unless user && event && user.guardian.can_export_event_registrations?(event)
      return if args[:include_email] && !user.admin?

      url =
        DiscourseEvents::Events::RegistrationExport.download_url(
          event,
          user,
          include_email: args.fetch(:include_email),
        )
      UserExport.transaction do
        post =
          SystemMessage.create_from_system_user(
            user,
            :csv_export_succeeded,
            export_title: I18n.t("event_registration.export_title", locale: user.effective_locale),
            download_link: "[event-registrations.zip](#{url})",
          )
        UserExport.create!(user:, topic: post.topic, file_name: "event-registrations")
        post.topic.update_status("closed", true, Discourse.system_user)
      end
    end
  end
end
