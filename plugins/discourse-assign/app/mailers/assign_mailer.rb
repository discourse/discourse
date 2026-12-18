# frozen_string_literal: true

class AssignMailer < ActionMailer::Base
  include Email::BuildEmailHelper

  def self.levels
    @levels ||= Enum.new(never: "never", different_users: "different_users", always: "always")
  end

  def send_assignment(assignee, topic, assigned_by)
    opts = {
      template: "assign_mailer",
      topic_title: topic.title,
      assignee_name: assigned_by.username,
      topic_excerpt: topic.excerpt,
      topic_link: topic.url,
      url: topic.relative_url,
      add_unsubscribe_link: true,
      unsubscribe_url: UnsubscribeKey.create_url_for(assignee, "assignment"),
    }
    build_email(assignee.email, opts)
  end
end
