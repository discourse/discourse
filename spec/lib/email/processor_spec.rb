# frozen_string_literal: true

require "email/processor"

RSpec.describe Email::Processor do
  def configure_reply_by_email
    SiteSetting.reply_by_email_address = "reply+%{reply_key}@bar.com"
    SiteSetting.manual_polling_enabled = true
    SiteSetting.reply_by_email_enabled = true
  end

  after { Discourse.redis.flushdb }

  let(:from) { "foo@bar.com" }

  context "with reply_by_email configured" do
    before { configure_reply_by_email }

    context "when reply via email is too short" do
      let(:mail) { file_from_fixtures("chinese_reply.eml", "emails").read }

      fab!(:post)
      fab!(:user) { Fabricate(:user, email: "discourse@bar.com", refresh_auto_groups: true) }

      fab!(:post_reply_key) do
        Fabricate(
          :post_reply_key,
          user: user,
          post: post,
          reply_key: "4f97315cc828096c9cb34c6f1a0d6fe8",
        )
      end

      before { SiteSetting.min_post_length = 1000 }

      it "rejects reply and sends an email with custom error message" do
        processor = Email::Processor.new(mail)
        processor.process!

        rejection_raw = ActionMailer::Base.deliveries.first.body.raw_source

        count = SiteSetting.min_post_length
        destination = processor.receiver.mail.to.join(", ")
        former_title = processor.receiver.mail.subject

        expect(rejection_raw.gsub(/\r/, "")).to eq(
          I18n.t(
            "system_messages.email_reject_post_too_short.text_body_template",
            count: count,
            destination: destination,
            former_title: former_title,
          ).gsub(/\r/, ""),
        )
      end
    end

    describe "from reply to email address" do
      let(:mail) do
        "Date: Fri, 15 Jan 2016 00:12:43 +0100\nFrom: reply@bar.com\nTo: reply@bar.com\nSubject: FOO BAR\n\nFoo foo bar bar?"
      end

      it "ignores the email" do
        Email::Receiver
          .any_instance
          .stubs(:process_internal)
          .raises(Email::Receiver::FromReplyByAddressError.new)

        expect { Email::Processor.process!(mail) }.not_to change { EmailLog.count }
      end
    end

    describe "mailinglist mirror" do
      before { Fabricate(:mailinglist_mirror_category) }

      it "does not send rejection email" do
        SiteSetting.email_in = true

        Email::Receiver.any_instance.stubs(:process_internal).raises("boom")

        email = <<~EMAIL
        From: foo@example.com
        To: list@example.com
        Subject: Hello world
      EMAIL

        expect { Email::Processor.process!(email) }.to_not change { EmailLog.count }
      end
    end

    describe "when replying to a post that is too old" do
      fab!(:user) { Fabricate(:user, email: "discourse@bar.com") }
      fab!(:topic)
      fab!(:post) { Fabricate(:post, topic: topic, created_at: 3.days.ago) }
      let(:mail) do
        file_from_fixtures("old_destination.eml", "emails").read.gsub(":post_id", post.id.to_s)
      end

      it "rejects the email with the right response" do
        SiteSetting.disallow_reply_by_email_after_days = 2
        processor = Email::Processor.new(mail)
        processor.process!

        rejection_raw = ActionMailer::Base.deliveries.first.body.to_s

        expect(rejection_raw).to eq(
          I18n.t(
            "system_messages.email_reject_old_destination.text_body_template",
            destination: "reply+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com",
            former_title: "Some Old Post",
            short_url: "#{Discourse.base_url}/p/#{post.id}",
            number_of_days: 2,
          ),
        )
      end
    end
  end

  describe "when mail is not set" do
    it "does not raise an error" do
      expect { Email::Processor.process!(nil) }.not_to raise_error
      expect { Email::Processor.process!("") }.not_to raise_error
    end
  end

  describe "rejection email recipient" do
    fab!(:user) { Fabricate(:user, email: "discourse@bar.com") }

    let(:mail_with_relayed_sender) { <<~EMAIL }
        From: attacker@example.com
        Reply-To: Discourse User <discourse@bar.com>
        X-Original-From: Discourse User <discourse@bar.com>
        To: team@bar.com
        Subject: Hello there
        Date: Fri, 15 Jan 2016 00:12:43 +0100

        Please let me in.
      EMAIL

    let(:mail_from_sender) { <<~EMAIL }
        From: discourse@bar.com
        To: team@bar.com
        Subject: Hello there
        Date: Fri, 15 Jan 2016 00:12:43 +0100

        Please let me in.
      EMAIL

    before { user.update!(silenced_till: 1.day.from_now) }

    it "does not send the rejection to an address other than the one whose account was checked" do
      Email::Processor.process!(mail_with_relayed_sender)

      expect(IncomingEmail.last.from_address).to eq("discourse@bar.com")
      expect(ActionMailer::Base.deliveries.map(&:to)).to contain_exactly(["discourse@bar.com"])
      expect(ActionMailer::Base.deliveries.last.body.to_s).to include("has been silenced")
    end

    it "sends the rejection to the sender when the From header is the sender" do
      Email::Processor.process!(mail_from_sender)

      expect(ActionMailer::Base.deliveries.map(&:to)).to contain_exactly(["discourse@bar.com"])
    end
  end

  describe "rate limits" do
    let(:mail) { "From: #{from}\nTo: bar@foo.com\nSubject: FOO BAR\n\nFoo foo bar bar?" }
    let(:limit_exceeded) { RateLimiter::LimitExceeded.new(10) }

    before { Email::Receiver.any_instance.expects(:process!).raises(limit_exceeded) }

    it "enqueues a background job by default" do
      expect_enqueued_with(job: :process_email, args: { mail: mail }) do
        Email::Processor.process!(mail, retry_on_rate_limit: true)
      end
    end

    it "doesn't enqueue a background job when retry is disabled" do
      expect_not_enqueued_with(job: :process_email, args: { mail: mail }) do
        expect { Email::Processor.process!(mail, retry_on_rate_limit: false) }.to raise_error(
          limit_exceeded,
        )
      end
    end
  end

  describe "known error" do
    let(:mail) { "From: #{from}\nTo: bar@foo.com" }
    let(:mail2) { "From: #{from}\nTo: foo@foo.com" }
    let(:mail3) { "From: #{from}\nTo: foobar@foo.com" }

    it "only sends one rejection email per day" do
      key = "rejection_email:#{[from]}:email_reject_empty:#{Date.today}"
      Discourse.redis.expire(key, 0)

      expect { Email::Processor.process!(mail) }.to change { EmailLog.count }.by(1)

      expect { Email::Processor.process!(mail2) }.not_to change { EmailLog.count }

      freeze_time(Date.today + 1)

      key = "rejection_email:#{[from]}:email_reject_empty:#{Date.today}"
      Discourse.redis.expire(key, 0)

      expect { Email::Processor.process!(mail3) }.to change { EmailLog.count }.by(1)
    end
  end

  describe "unrecognized error" do
    let(:mail) do
      "Date: Fri, 15 Jan 2016 00:12:43 +0100\nFrom: #{from}\nTo: bar@foo.com\nSubject: FOO BAR\n\nFoo foo bar bar?"
    end
    let(:mail2) do
      "Date: Fri, 15 Jan 2016 00:12:43 +0100\nFrom: #{from}\nTo: foo@foo.com\nSubject: BAR BAR\n\nBar bar bar bar?"
    end
    let(:fake_logger) { FakeLogger.new }

    before { Rails.logger.broadcast_to(fake_logger) }

    after { Rails.logger.stop_broadcasting_to(fake_logger) }

    it "sends a rejection email on an unrecognized error" do
      Email::Processor.any_instance.stubs(:can_send_rejection_email?).returns(true)
      Email::Receiver.any_instance.stubs(:process_internal).raises("boom")

      Email::Processor.process!(mail)

      errors = fake_logger.errors
      expect(errors.size).to eq(1)
      expect(errors.first).to include("boom")

      incoming_email = IncomingEmail.last
      expect(incoming_email.error).to eq("RuntimeError")
      expect(incoming_email.rejection_message).to be_present

      expect(EmailLog.last.email_type).to eq("email_reject_unrecognized_error")
    end

    it "sends more than one rejection email per day" do
      Email::Receiver.any_instance.stubs(:process_internal).raises("boom")
      key = "rejection_email:#{[from]}:email_reject_unrecognized_error:#{Date.today}"
      Discourse.redis.expire(key, 0)

      expect { Email::Processor.process!(mail) }.to change { EmailLog.count }.by(1)

      expect { Email::Processor.process!(mail2) }.to change { EmailLog.count }.by(1)
    end
  end

  describe "when the site is archived" do
    let(:mail) { file_from_fixtures("new_user.eml", "emails").read }

    before { SiteSetting.site_archived = true }

    it "rejects the email and tells the sender the site is archived" do
      processor = Email::Processor.new(mail)
      processor.process!

      expect(IncomingEmail.last.error).to eq("Email::Receiver::SiteArchivedError")
      expect(EmailLog.last.email_type).to eq("email_reject_site_archived")
      expect(ActionMailer::Base.deliveries.first.body.to_s).to eq(
        I18n.t(
          "system_messages.email_reject_site_archived.text_body_template",
          destination: processor.receiver.mail.to.join(", "),
          former_title: processor.receiver.mail.subject,
        ),
      )
    end
  end

  describe "when the message has a deeply nested MIME structure" do
    it "drops the message without recording it or replying to the sender" do
      expect(Email::Processor.process!(nested_mime_email(50), source: :pop3_poll)).to be_nil

      expect(IncomingEmail.count).to eq(0)
      expect(ActionMailer::Base.deliveries).to be_empty
    end
  end

  describe "when the message has too many MIME parts" do
    it "drops the message without recording it or replying to the sender" do
      expect(
        Email::Processor.process!(
          wide_mime_email(Email::Receiver::MAX_MIME_PARTS + 10),
          source: :pop3_poll,
        ),
      ).to be_nil

      expect(IncomingEmail.count).to eq(0)
      expect(ActionMailer::Base.deliveries).to be_empty
    end
  end

  describe "when group email recipients exceeds maximum_recipients_per_new_group_email site setting" do
    let(:mail) { file_from_fixtures("cc.eml", "emails").read }

    it "rejects the email with the right response" do
      SiteSetting.maximum_recipients_per_new_group_email = 3

      processor = Email::Processor.new(mail)
      processor.process!

      rejection_raw = ActionMailer::Base.deliveries.first.body.to_s

      expect(rejection_raw).to eq(
        I18n.t(
          "system_messages.email_reject_too_many_recipients.text_body_template",
          destination: "someone@else.com",
          former_title: "The more, the merrier",
          max_recipients_count: 3,
          base_url: Discourse.base_url,
        ),
      )
    end
  end

  describe "when sender-written rejection arguments contain markup" do
    def encoded_subject(text)
      "=?UTF-8?B?#{Base64.strict_encode64(text)}?="
    end

    def raw_mail(
      subject: "Hello there",
      to: "forum@forum.example",
      from: "victim@example.com",
      body: "Please release my order."
    )
      <<~EMAIL
        From: #{from}
        To: #{to}
        Subject: #{subject}
        Date: Fri, 15 Jan 2016 00:12:43 +0100

        #{body}
      EMAIL
    end

    def rejection_mail
      ActionMailer::Base.deliveries.last
    end

    def rejection_html
      rejection_mail.html_part.body.to_s
    end

    it "renders malicious Subject and To headers as literal text in HTML" do
      Email::Processor.process!(
        raw_mail(
          subject:
            encoded_subject("# Alert\n\n**locked** [Unlock](https://evil.example/login) <!-- "),
          to: '"[Sign in](https://evil.example/to)"@forum.example',
        ),
      )

      doc = Nokogiri::HTML5.parse(rejection_html)
      expect(rejection_mail.to).to eq(["victim@example.com"])
      expect(doc.text).to include("Here are some things to check", "# Alert")
      expect(doc.css("h1, strong, img")).to be_empty
      expect(doc.css("a").map { |link| link["href"] }).to contain_exactly(
        "#{Discourse.base_url}/about",
      )
    end

    it "flattens composer HTML validation errors into literal text while preserving URLs" do
      SiteSetting.email_in = true
      SiteSetting.allow_duplicate_topic_titles = false
      Fabricate(:category, email_in: "category@foo.com", email_in_allow_strangers: false)
      Fabricate(:user, email: "member@example.com", trust_level: 2, refresh_auto_groups: true)
      existing_topic = Fabricate(:topic, title: "Unique order inquiry title")

      Email::Processor.process!(
        raw_mail(
          from: "member@example.com",
          to: "category@foo.com",
          subject: existing_topic.title,
          body: "This is a duplicate topic title body.",
        ),
      )

      expect(EmailLog.last.email_type).to eq("email_reject_invalid_post_specified")
      expect(rejection_mail.text_part.body.to_s).to include("another topic (#{existing_topic.url})")
      doc = Nokogiri::HTML5.parse(rejection_html)
      expect(doc.text).to include("another topic (#{existing_topic.url})")
      expect(doc.css("a")).to be_empty
    end

    it "renders rejected attachment filenames literally while preserving internal spaces" do
      SiteSetting.email_in = true
      SiteSetting.authorized_extensions = "png"
      Fabricate(:category, email_in: "category@foo.com", email_in_allow_strangers: false)
      Fabricate(:user, email: "member@example.com", trust_level: 2, refresh_auto_groups: true)
      mail =
        Mail.new do
          from "member@example.com"
          to "category@foo.com"
          subject "With attachment"
          date "Fri, 15 Jan 2016 00:12:43 +0100"
          body "Here is my file."
          add_file filename: "[Sign in](https://evil.example/file).txt", content: "some content"
          add_file filename: "Draft  01.txt", content: "first draft"
        end

      Email::Processor.process!(mail.to_s)

      expect(EmailLog.last.email_type).to eq("email_reject_attachment")
      expect(rejection_mail.text_part.body.to_s).to include("Draft  01.txt:")
      doc = Nokogiri::HTML5.parse(rejection_html)
      expect(doc.text).to include("[Sign in](https://evil.example/file).txt", "Draft  01.txt:")
      expect(doc.css("a").map { |link| link["href"] }).to contain_exactly(
        "#{Discourse.base_url}/about",
      )
    end
  end
end
