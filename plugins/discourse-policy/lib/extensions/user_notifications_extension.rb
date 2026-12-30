# frozen_string_literal: true

module DiscoursePolicy::UserNotificationsExtension
  def policy_email(user, opts)
    build_summary_for(user)
    @preferences_path = "#{Discourse.base_url}/my/preferences/emails"

    @unsubscribe_link = UnsubscribeKey.create_url_for(user, "policy_email")
    opts[:add_unsubscribe_link] = true
    opts[:unsubscribe_url] = @unsubscribe_link

    @post = opts[:post]
    @topic_title = @post.topic.title
    @classes = Rtl.new(user).css_class
    @first_footer_classes = "highlight"
    opts[:subject] = I18n.t("user_notifications.policy_email.subject", topic_title: @topic_title)

    build_email(user.email, opts)
  end
end
