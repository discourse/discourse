# frozen_string_literal: true

class SubscriptionMailer < ActionMailer::Base
  include Email::BuildEmailHelper

  def confirm_unsubscribe(user, opts = {})
    build_email user.email,
                template: "unsubscribe_mailer",
                site_title: SiteSetting.title,
                site_domain_name: Discourse.current_hostname,
                confirm_unsubscribe_link:
                  UnsubscribeKey.create_url_for(user, UnsubscribeKey::ALL_TYPE)
  end
end
