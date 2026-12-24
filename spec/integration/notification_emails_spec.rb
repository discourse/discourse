# frozen_string_literal: true

RSpec.describe "Notification emails" do
  fab!(:topic)
  fab!(:first_post) { Fabricate(:post, topic: topic) }
  fab!(:poster) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:watcher, :user)
  fab!(:moderator)

  before do
    SiteSetting.email_time_window_mins = 0
    watcher.user_option.update!(email_in_reply_to: true)
    TopicUser.change(
      watcher.id,
      topic.id,
      notification_level: TopicUser.notification_levels[:watching],
    )
    SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
    Jobs.run_immediately!
    sign_in(poster)
  end

  def create_reply_to(parent)
    post "/posts.json",
         params: {
           raw: "a public reply",
           topic_id: topic.id,
           reply_to_post_number: parent.post_number,
         }

    expect(response.status).to eq(200)
    Notification.find_by(user_id: watcher.id, topic_id: topic.id)
  end

  def notification_mail(notification)
    ActionMailer::Base.deliveries.clear
    NotificationEmailer.enable
    NotificationEmailer.process_notification(notification)
    mail = ActionMailer::Base.deliveries.find { |delivery| delivery.to == [watcher.email] }
    expect(mail).to be_present
    mail
  end

  it "includes a parent post that the recipient can see" do
    parent = Fabricate(:post, topic: topic, raw: "visible parent contents")
    mail = notification_mail(create_reply_to(parent))

    expect(mail.html_part.body.to_s).to include("visible parent contents")
  end

  it "does not include a hidden parent post" do
    hidden_parent =
      Fabricate(
        :post,
        topic: topic,
        hidden: true,
        user: Fabricate(:user, username: "hiddenparent"),
        raw: "hidden parent contents",
      )
    mail = notification_mail(create_reply_to(hidden_parent))

    aggregate_failures do
      expect(mail.to).to eq([watcher.email])
      expect(mail.html_part.body.to_s).not_to include(
        "hidden parent contents",
        hidden_parent.username,
      )
    end
  end

  it "does not include a whisper parent post" do
    whisper_parent =
      Fabricate(
        :post,
        topic: topic,
        user: Fabricate(:user, username: "whisperparent"),
        raw: "whisper parent contents",
      )
    notification = create_reply_to(whisper_parent)

    sign_in(moderator)
    put "/posts/#{whisper_parent.id}/post_type.json", params: { post_type: Post.types[:whisper] }
    expect(response.status).to eq(200)
    expect(whisper_parent.reload).to be_whisper

    mail = notification_mail(notification)

    aggregate_failures do
      expect(mail.to).to eq([watcher.email])
      expect(mail.html_part.body.to_s).not_to include(
        "whisper parent contents",
        whisper_parent.username,
      )
    end
  end
end
