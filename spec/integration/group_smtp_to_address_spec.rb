# frozen_string_literal: true

RSpec.describe "group SMTP to address" do
  it "keeps a PM recipient's registered email out of group SMTP notification headers" do
    SiteSetting.enable_smtp = true
    SiteSetting.manual_polling_enabled = true
    SiteSetting.reply_by_email_address = "test+%{reply_key}@test.com"
    SiteSetting.reply_by_email_enabled = true
    Jobs.run_immediately!

    group = Fabricate(:smtp_group, name: "support")
    group.update!(messageable_level: Group::ALIAS_LEVELS[:everyone])
    author = Fabricate(:user, refresh_auto_groups: true)
    recipient = Fabricate(:user, email: "private-recipient@example.com", refresh_auto_groups: true)
    responder = Fabricate(:user, refresh_auto_groups: true)
    group.add(responder)

    sign_in(author)
    get "/u/#{recipient.username}/emails.json"
    expect(response.status).to eq(403)

    post "/posts.json",
         params: {
           raw: "Help with my account",
           title: "A support request",
           archetype: Archetype.private_message,
           target_recipients: "#{group.name},#{recipient.username}",
         }
    expect(response.status).to eq(200)
    topic = Post.last.topic
    ActionMailer::Base.deliveries.clear

    sign_in(responder)
    post "/posts.json", params: { topic_id: topic.id, raw: "I can help" }
    expect(response.status).to eq(200)

    sent_mail = ActionMailer::Base.deliveries.find { |mail| mail.from == [group.smtp_from_address] }
    expect(sent_mail).to be_present
    expect(sent_mail.to).to eq([group.smtp_from_address])
    expect(sent_mail.encoded).not_to include(recipient.email, author.email)
    expect(sent_mail.cc).not_to include(recipient.email)
    expect(sent_mail.bcc).to include(recipient.email, author.email)
    expect(sent_mail.smtp_envelope_to).to contain_exactly(recipient.email, author.email)
    expect(sent_mail.smtp_envelope_to).not_to include(group.smtp_from_address)

    email_log = EmailLog.find_by(message_id: sent_mail.message_id)
    expect(email_log.to_address).to eq(recipient.email)
    expect(email_log.user_id).to eq(recipient.id)
    incoming_email = IncomingEmail.find_by(message_id: sent_mail.message_id)
    expect(incoming_email.to_addresses).to eq(recipient.email)
  end
end
