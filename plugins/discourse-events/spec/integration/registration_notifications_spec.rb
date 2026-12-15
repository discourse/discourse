# frozen_string_literal: true

RSpec.describe "Event registration report notifications" do
  fab!(:host, :user)
  fab!(:cohost, :admin)
  fab!(:event) { Fabricate(:event, user: host) }
  fab!(:registration) { Fabricate(:event_registration, event:) }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    event.update!(host_user_ids: [cohost.id])
    Jobs::ReportEventRegistrations.new.execute(event_id: event.id)
  end

  it "notifies a newly added host about the next registration and respects existing mutes" do
    new_host = Fabricate(:user)
    topic = Topic.find(event.reload.registration_topic_id)
    topic.notifier.mute!(cohost.id)
    event.update!(host_user_ids: [])
    event.update!(host_user_ids: [cohost.id, new_host.id])

    submission = Fabricate(:event_registration, event:)
    Jobs::ReportEventRegistrations.new.execute(event_id: event.id)
    Jobs::PostAlert.new.execute(post_id: submission.reload.report_post_id, new_record: true)

    alerts = Notification.where(topic:, notification_type: Notification.types[:private_message])
    expect(alerts.pluck(:user_id)).to contain_exactly(host.id, new_host.id)
    expect(topic.notifier.muted?(cohost.id)).to be(true)
  end

  it "emails only a generic subject and report link for the summary, submission and replies" do
    report = Post.find(registration.reload.report_post_id)
    topic = report.topic
    reply =
      create_post(
        user: host,
        topic:,
        reply_to_post_number: report.post_number,
        raw: "I have arranged the requested assistance.",
      )
    UploadReference.ensure_exist!(upload_ids: [Fabricate(:upload).id], target: reply)
    cohost.user_option.update!(email_in_reply_to: true)
    [topic.first_post, report, reply].each do |post|
      mail =
        UserNotifications.user_private_message(
          cohost,
          post:,
          notification_type: "posted",
          notification_data_hash: {
            topic_title: topic.title,
            original_username: post.username,
          },
        ).message
      mail.expects(:deliver!)
      Email::Sender.new(mail, :user_private_message, cohost).send
      expect(mail.subject).to eq(I18n.t("event_registration.notification_title"))
      expect(mail.attachments).to be_empty
      expect(mail.header["List-Archive"]).to be_nil
      expect(EmailLog.exists?(post_id: post.id, user_id: cohost.id)).to be(true)
      [mail.text_part.body.decoded, mail.html_part.body.decoded].each do |body|
        expect(body).to include(post.full_url(without_slug: true))
        expect(body).not_to include(
          topic.title,
          registration.username,
          registration.answers.fetch("notes"),
          reply.raw,
        )
      end
    end
    event.update!(host_user_ids: [])
    expect(UserNotifications.mailing_list_notify(cohost, reply).message).to be_a(
      ActionMailer::Base::NullMail,
    )
  end

  it "keeps both the live alert and the queued push generic, including when translations exist" do
    report = Post.find(registration.reload.report_post_id)
    SiteSetting.content_localization_enabled = true
    SiteSetting.allowed_user_locales = "all"
    cohost.update!(last_seen_at: 10.minutes.ago, locale: "ja")
    Fabricate(:post_localization, post: report)
    Fabricate(:topic_localization, topic: report.topic)
    Fabricate(:bound_push_subscription, user: cohost)
    title = I18n.t("event_registration.notification_title", locale: cohost.effective_locale)

    alerts =
      MessageBus.track_publish("/notification-alert/#{cohost.id}") do
        PostAlerter.create_notification_alert(
          user: cohost,
          post: report,
          notification_type: Notification.types[:private_message],
          excerpt: report.raw,
          username: registration.username,
        )
      end
    payload = alerts.sole.data
    expect(payload).to include(
      topic_title: title,
      translated_title: title,
      excerpt: "",
      post_url: report.url(without_slug: true),
    )
    expect(payload).not_to have_key(:username)
    queued = Jobs::DeliverPushNotification.jobs.sole.fetch("args").first.deep_symbolize_keys
    expect(queued.fetch(:payload)).to eq(payload)

    PushNotificationPusher.expects(:push).with(cohost, payload.with_indifferent_access).once
    HubPushNotificationPusher.expects(:push).with(cohost, payload.with_indifferent_access).once
    Jobs::DeliverPushNotification.new.execute(queued)

    event.update!(host_user_ids: [])
    Jobs::DeliverPushNotification.new.execute(queued)
  end

  it "rechecks access when a browser push waits in the secondary delivery queue" do
    report = Post.find(registration.reload.report_post_id)
    cohost.update!(last_seen_at: 10.minutes.ago)
    SiteSetting.push_notification_trusted_hosts = ""
    Fabricate(:bound_push_subscription, user: cohost)
    PostAlerter.create_notification_alert(
      user: cohost,
      post: report,
      notification_type: Notification.types[:private_message],
    )
    Jobs::DeliverPushNotification.drain
    expect(Jobs::DeliverUntrustedPushNotifications.jobs.size).to eq(1)

    event.update!(host_user_ids: [])
    WebPush.expects(:payload_send).never
    Jobs::DeliverUntrustedPushNotifications.drain
  end
end
