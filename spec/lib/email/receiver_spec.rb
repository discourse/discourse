# frozen_string_literal: true

require "email/receiver"

RSpec.describe Email::Receiver do
  before { SiteSetting.email_in = true }

  def configure_reply_by_email
    SiteSetting.reply_by_email_address = "reply+%{reply_key}@bar.com"
    SiteSetting.manual_polling_enabled = true
    SiteSetting.reply_by_email_enabled = true
  end

  def process(email_name, opts = {})
    Email::Receiver.new(email(email_name), opts).process!
  end

  it "preserves the sender date when creating a topic by email" do
    Fabricate(:category, email_in: "category@foo.com", email_in_allow_strangers: true)
    mail = Mail.read_from_string(email(:new_user))

    Email::Receiver.new(mail.to_s).process!

    expect(Post.last.post_number).to eq(1)
    expect(Post.last.created_at).to eq_time(mail.date)
    expect(Post.last.topic.created_at).to eq_time(mail.date)
  end

  describe "MIME structure depth" do
    it "raises a MaxMimeDepthExceededError when the message is nested too deeply" do
      expect {
        Email::Receiver.new(nested_mime_email(Email::Receiver::MAX_MIME_DEPTH + 10))
      }.to raise_error(Email::Receiver::MaxMimeDepthExceededError)
    end

    it "accepts a message nested within the maximum depth" do
      expect {
        Email::Receiver.new(nested_mime_email(Email::Receiver::MAX_MIME_DEPTH - 1))
      }.to_not raise_error
    end

    it "raises a MaxMimeDepthExceededError when message/rfc822 parts are nested too deeply" do
      inner = +""
      (Email::Receiver::MAX_MIME_DEPTH + 5).times { inner << "Content-Type: message/rfc822\n\n" }
      inner << "Content-Type: text/plain\n\nhello\n"

      raw = <<~EMAIL
        From: two@foo.com
        To: team@bar.com
        Subject: Nested RFC822
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <nested-rfc822@foo.bar.mail>
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="outer"

        --outer
        #{inner}
        --outer--
      EMAIL

      expect { Email::Receiver.new(raw) }.to raise_error(Email::Receiver::MaxMimeDepthExceededError)
    end

    it "rejects message/rfc822 parts hiding deep nesting behind transfer encodings or lone CR" do
      levels = Email::Receiver::MAX_MIME_DEPTH + 5
      qp_tree = +"Content-Type: multipart/mixed; boundary=3Dh0\n\n"
      levels.times do |level|
        qp_tree << "--3Dh#{level}\n"
        if level == levels - 1
          qp_tree << "Content-Type: text/plain\n\nhi\n"
        else
          qp_tree << "Content-Type: multipart/mixed; boundary=3Dh#{level + 1}\n\n"
        end
      end

      plain_tree = +"Content-Type: multipart/mixed; boundary=h0\n\n"
      levels.times do |level|
        plain_tree << "--h#{level}\n"
        if level == levels - 1
          plain_tree << "Content-Type: text/plain\n\nhi\n"
        else
          plain_tree << "Content-Type: multipart/mixed; boundary=h#{level + 1}\n\n"
        end
      end

      cr_header_tree = "Content-Type: text/plain\r\r#{plain_tree}"
      cr_body_tree = plain_tree.sub("\n\n--h0\n", "\n\nhello\r--h0\n")

      [
        ["quoted-printable", qp_tree],
        ["quoted_printable", qp_tree],
        ["7bit", cr_body_tree],
        ["8bit", cr_header_tree],
        ["x-unknown", cr_header_tree],
      ].each do |encoding, body|
        raw = <<~EMAIL
          From: two@foo.com
          To: team@bar.com
          Subject: Hidden RFC822
          Date: Fri, 15 Jan 2016 00:12:43 +0100
          Message-ID: <hidden-rfc822@foo.bar.mail>
          MIME-Version: 1.0
          Content-Type: multipart/mixed; boundary="outer"

          --outer
          Content-Type: message/rfc822
          Content-Transfer-Encoding: #{encoding}

          #{body}
          --outer--
        EMAIL

        expect { Email::Receiver.new(raw) }.to raise_error(
          Email::Receiver::MaxMimeDepthExceededError,
        )
      end
    end

    it "validates nested quoted-printable message/rfc822 parts in linear parses" do
      layers = Email::Receiver::MAX_MIME_DEPTH - 2
      nested = +"=3D" * layers + "20\n"
      layers.times do
        nested =
          "Content-Type: message/rfc822\nContent-Transfer-Encoding: quoted-printable\n\n#{nested}"
      end

      raw = <<~EMAIL
        From: two@foo.com
        To: team@bar.com
        Subject: Nested QP RFC822
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <nested-qp-rfc822@foo.bar.mail>
        MIME-Version: 1.0
        #{nested}
      EMAIL

      allow(Mail).to receive(:new).and_call_original

      expect { Email::Receiver.new(raw) }.to_not raise_error
      expect(Mail).to have_received(:new).at_most(layers + 2).times
    end
  end

  describe "MIME structure width" do
    it "raises a MaxMimePartsExceededError when the message has too many parts" do
      expect {
        Email::Receiver.new(wide_mime_email(Email::Receiver::MAX_MIME_PARTS + 10))
      }.to raise_error(Email::Receiver::MaxMimePartsExceededError)
    end

    it "rejects a wide message with a blank boundary before building its parts" do
      allow(Mail::Part).to receive(:new).and_call_original

      [nil, "", " "].each do |boundary|
        expect {
          Email::Receiver.new(
            wide_mime_email(Email::Receiver::MAX_MIME_PARTS + 10, boundary: boundary),
          )
        }.to raise_error(Email::Receiver::MaxMimePartsExceededError)
      end

      expect(Mail::Part).not_to have_received(:new)
    end

    it "accepts a message within the maximum number of parts" do
      expect {
        Email::Receiver.new(wide_mime_email(Email::Receiver::MAX_MIME_PARTS - 1))
      }.to_not raise_error
    end

    it "raises a MaxMimePartsExceededError when a message/rfc822 part has too many MIME parts" do
      embedded = wide_mime_email(Email::Receiver::MAX_MIME_PARTS + 10)
      raw = <<~EMAIL
        From: two@foo.com
        To: team@bar.com
        Subject: Wide RFC822
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <wide-rfc822@foo.bar.mail>
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="outer"

        --outer
        Content-Type: message/rfc822

        #{embedded}
        --outer--
      EMAIL

      expect { Email::Receiver.new(raw) }.to raise_error(Email::Receiver::MaxMimePartsExceededError)
    end

    it "raises a MaxMimePartsExceededError when nested message/rfc822 parts exceed the parse budget" do
      chain = +"Content-Type: text/plain\n\nhi\n"
      12.times { chain = "Content-Type: message/rfc822\n\n#{chain}" }

      raw = +"From: two@foo.com\nTo: team@bar.com\nSubject: Wide nested RFC822\n"
      raw << "Date: Fri, 15 Jan 2016 00:12:43 +0100\nMessage-ID: <wide-nested@foo.bar.mail>\n"
      raw << "MIME-Version: 1.0\nContent-Type: multipart/mixed; boundary=\"outer\"\n\n"
      100.times { raw << "--outer\n#{chain}" }
      raw << "--outer--\n"

      expect { Email::Receiver.new(raw) }.to raise_error(Email::Receiver::MaxMimePartsExceededError)
    end
  end

  it "ignores a forwarded email's recipients when they push the total over the limit" do
    SiteSetting.email_in = true
    SiteSetting.maximum_recipients_per_new_group_email = 3
    group = Fabricate(:group, incoming_email: "team@bar.com")
    addresses = Array.new(3) { |index| "recipient#{index}@example.com" }

    mail = <<~EMAIL
      From: sender@foo.com
      To: #{group.incoming_email}
      Subject: Fwd: Announcement
      Date: Fri, 15 Jan 2016 00:12:43 +0100
      Content-Type: text/plain

      Please have a look at this.

      ---------- Forwarded message ---------
      From: author@foo.com
      Date: Thu, 14 Jan 2016 00:12:43 +0100
      Subject: Announcement
      Cc: #{addresses.join(", ")}

      This is the announcement.
    EMAIL

    topic = Email::Receiver.new(mail).process!.topic

    expect(topic.allowed_users.map(&:email)).to contain_exactly("sender@foo.com")
    expect(topic.incoming_email.first.cc_addresses).to be_blank
  end

  context "when email is addressed to an automatic group" do
    let(:group) { Group.find(Group::AUTO_GROUPS[:moderators]) }

    before { group.update!(incoming_email: "meat@bar.com") }

    it "creates a private message in the group inbox" do
      expect { process(:encoded_display_name) }.to change(Topic, :count).by(1)

      topic = Topic.last
      expect(topic).to be_private_message
      expect(topic.allowed_groups).to contain_exactly(group)
    end
  end

  it "raises an EmptyEmailError when 'mail_string' is blank" do
    expect { Email::Receiver.new(nil) }.to raise_error(Email::Receiver::EmptyEmailError)
    expect { Email::Receiver.new("") }.to raise_error(Email::Receiver::EmptyEmailError)
  end

  it "raises a ScreenedEmailError when email address is screened" do
    ScreenedEmail.expects(:should_block?).with("screened@mail.com").returns(true)
    expect { process(:screened_email) }.to raise_error(Email::Receiver::ScreenedEmailError)
  end

  it "raises a SiteArchivedError when the site is archived" do
    SiteSetting.site_archived = true
    expect { process(:new_user) }.to raise_error(Email::Receiver::SiteArchivedError)
  end

  it "raises EmailNotAllowed when email address is not on allowlist" do
    SiteSetting.allowed_email_domains = "example.com|bar.com"
    Fabricate(:group, incoming_email: "some_group@bar.com")
    expect { process(:blocklist_allowlist_email) }.to raise_error(Email::Receiver::EmailNotAllowed)
  end

  it "raises EmailNotAllowed when email address is on blocklist" do
    SiteSetting.blocked_email_domains = "email.com|mail.com"
    Fabricate(:group, incoming_email: "some_group@bar.com")
    expect { process(:blocklist_allowlist_email) }.to raise_error(Email::Receiver::EmailNotAllowed)
  end

  it "raises an UserNotFoundError when staged users are disabled" do
    SiteSetting.enable_staged_users = false
    expect { process(:user_not_found) }.to raise_error(Email::Receiver::UserNotFoundError)
  end

  it "raises an AutoGeneratedEmailError when the mail is auto generated" do
    expect { process(:auto_generated_precedence) }.to raise_error(
      Email::Receiver::AutoGeneratedEmailError,
    )
    expect { process(:auto_generated_header) }.to raise_error(
      Email::Receiver::AutoGeneratedEmailError,
    )
  end

  it "raises a NoBodyDetectedError when the body is blank" do
    expect { process(:no_body) }.to raise_error(Email::Receiver::NoBodyDetectedError)
  end

  it "raises a NoSenderDetectedError when the From header is missing" do
    expect { process(:no_from) }.to raise_error(Email::Receiver::NoSenderDetectedError)
  end

  it "raises an InactiveUserError when the sender is inactive" do
    Fabricate(:user, email: "inactive@bar.com", active: false)
    expect { process(:inactive_sender) }.to raise_error(Email::Receiver::InactiveUserError)
  end

  it "raises a SilencedUserError when the sender has been silenced" do
    Fabricate(:user, email: "silenced@bar.com", silenced_till: 1.year.from_now)
    expect { process(:silenced_sender) }.to raise_error(Email::Receiver::SilencedUserError)
  end

  it "raises a BadDestinationAddress when destinations aren't matching any of the incoming emails" do
    expect { process(:bad_destinations) }.to raise_error(Email::Receiver::BadDestinationAddress)
  end

  it "logs a blank error" do
    Email::Receiver.any_instance.stubs(:process_internal).raises(RuntimeError, "")
    begin
      process(:existing_user)
    rescue StandardError
      RuntimeError
    end
    expect(IncomingEmail.last.error).to eq("RuntimeError")
  end

  it "strips null bytes from the subject" do
    expect { process(:null_byte_in_subject) }.to raise_error(Email::Receiver::BadDestinationAddress)
  end

  describe "#process!" do
    fab!(:sender) { Fabricate(:user, email: "sender@example.com", refresh_auto_groups: true) }
    fab!(:group) { Fabricate(:group, incoming_email: "support@example.com") }
    fab!(:category) { Fabricate(:category, email_in: "category@example.com") }
    fab!(:group_topic) do
      Fabricate(:group_private_message_topic, user: sender, recipient_group: group)
    end
    fab!(:group_post) { Fabricate(:post, topic: group_topic, user: sender) }
    fab!(:category_post) do
      Fabricate(:post, user: sender, topic: Fabricate(:topic, category: category))
    end
    fab!(:private_post) do
      Fabricate(:post, user: sender, topic: Fabricate(:private_message_topic, user: sender))
    end

    before { configure_reply_by_email }

    def incoming_message(to:, reply_to: nil)
      Mail
        .new do
          from "sender@example.com"
          self.to = to
          subject "Account support request"
          date Time.current
          in_reply_to reply_to if reply_to
          body "Please help me resolve the issue with my account."
        end
        .to_s
    end

    shared_examples "a restricted email sender" do |restriction_error|
      context "when emailing a configured group inbox" do
        it "creates a private conversation with the group" do
          post = Email::Receiver.new(incoming_message(to: group.incoming_email)).process!

          expect(post).to be_persisted
          expect(post.user).to eq(sender)
          expect(post.topic).to be_private_message
          expect(post.topic.allowed_groups).to contain_exactly(group)
          expect(IncomingEmail.last.post_id).to eq(post.id)
        end
      end

      context "when replying to a group inbox conversation" do
        it "adds the email to the existing conversation" do
          key = Fabricate(:post_reply_key, user: sender, post: group_post)
          mail = incoming_message(to: "reply+#{key.reply_key}@bar.com")

          expect { Email::Receiver.new(mail).process! }.to change { group_topic.posts.count }.by(
            1,
          ).and not_change(Topic, :count)
        end
      end

      context "when emailing a category" do
        it "rejects the email without creating a post" do
          mail = incoming_message(to: category.email_in)

          expect { Email::Receiver.new(mail).process! }.to raise_error(
            restriction_error,
          ).and not_change(Post, :count)
        end
      end
    end

    context "when the sender is inactive" do
      before { sender.update!(active: false) }

      include_examples "a restricted email sender", Email::Receiver::InactiveUserError
    end

    context "when the sender is silenced" do
      before { sender.update!(silenced_till: 1.year.from_now) }

      include_examples "a restricted email sender", Email::Receiver::SilencedUserError
    end

    context "when the sender is suspended" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      include_examples "a restricted email sender", Email::Receiver::SuspendedUserError
    end

    context "when a suspended user emails a group without a configured incoming address" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "rejects the email without creating a conversation" do
        address = group.incoming_email
        group.update!(incoming_email: nil, email_username: address)

        expect { Email::Receiver.new(incoming_message(to: address)).process! }.to raise_error(
          Email::Receiver::SuspendedUserError,
        ).and not_change(Post, :count)
      end
    end

    context "when a suspended user replies after the group's incoming address is removed" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "rejects the email without adding a reply" do
        group.update!(incoming_email: nil)
        key = Fabricate(:post_reply_key, user: sender, post: group_post)
        mail = incoming_message(to: "reply+#{key.reply_key}@bar.com")

        expect { Email::Receiver.new(mail).process! }.to raise_error(
          Email::Receiver::SuspendedUserError,
        ).and not_change(Post, :count)
      end
    end

    context "when a suspended user replies to a category topic" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "rejects the email without adding a reply" do
        key = Fabricate(:post_reply_key, user: sender, post: category_post)
        mail = incoming_message(to: "reply+#{key.reply_key}@bar.com")

        expect { Email::Receiver.new(mail).process! }.to raise_error(
          Email::Receiver::SuspendedUserError,
        ).and not_change(Post, :count)
      end
    end

    context "when a suspended user replies to an individual private conversation" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "rejects the email without adding a reply" do
        key = Fabricate(:post_reply_key, user: sender, post: private_post)
        mail = incoming_message(to: "reply+#{key.reply_key}@bar.com")

        expect { Email::Receiver.new(mail).process! }.to raise_error(
          Email::Receiver::SuspendedUserError,
        ).and not_change(Post, :count)
      end
    end

    context "when a suspended user copies another person on an email to a group inbox" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "creates the conversation without adding or notifying that person" do
        recipient = Fabricate(:user)
        mail = Mail.new(incoming_message(to: [group.incoming_email, recipient.email]))
        mail.cc = recipient.email
        mail.bcc = recipient.email
        Jobs.run_immediately!

        post = Email::Receiver.new(mail.to_s).process!

        expect(post.topic.allowed_users).to contain_exactly(sender)
        expect(TopicUser.exists?(topic: post.topic, user: recipient)).to eq(false)
        expect(
          recipient.notifications.where(notification_type: Notification.types[:private_message]),
        ).to be_empty
      end
    end

    context "when a suspended user forwards another person's email using create_replies" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "creates the conversation as the sender without adding the original writer or copied recipients" do
        recipient = Fabricate(:user)
        SiteSetting.forwarded_emails_behaviour = "create_replies"
        mail = Mail.read_from_string(email(:forwarded_email_1))
        mail.from = "Forwarder <#{sender.email}>"
        mail.to = group.incoming_email
        mail.cc = recipient.email
        Jobs.run_immediately!

        Email::Receiver.new(mail.to_s).process!

        expect(Topic.last.allowed_users).to contain_exactly(sender)
        expect(TopicUser.exists?(topic: Topic.last, user: recipient)).to eq(false)
        expect(
          recipient.notifications.where(notification_type: Notification.types[:private_message]),
        ).to be_empty
        expect(Topic.last.first_post.user).to eq(sender)
      end
    end

    context "when a suspended user's address matches a group address and forwarding uses create_replies" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "creates the conversation as the suspended sender without adding other participants" do
        recipient = Fabricate(:user)
        embedded_author = Fabricate(:user, email: "some@one.com")
        address = group.incoming_email
        group.update!(incoming_email: "#{address}|#{sender.email}")
        SiteSetting.forwarded_emails_behaviour = "create_replies"
        mail = Mail.read_from_string(email(:forwarded_email_1))
        mail.from = "Forwarder <#{sender.email}>"
        mail.to = address
        mail.cc = recipient.email
        Jobs.run_immediately!

        Email::Receiver.new(mail.to_s).process!

        expect(Topic.last.allowed_users).to contain_exactly(sender)
        expect(TopicUser.exists?(topic: Topic.last, user: recipient)).to eq(false)
        expect(TopicUser.exists?(topic: Topic.last, user: embedded_author)).to eq(false)
        expect(
          recipient.notifications.where(notification_type: Notification.types[:private_message]),
        ).to be_empty
        expect(
          embedded_author.notifications.where(
            notification_type: Notification.types[:private_message],
          ),
        ).to be_empty
        expect(Topic.last.first_post.user).to eq(sender)
      end
    end

    context "when a suspended user's address matches a group address and forwarding uses quote" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "creates the conversation as the suspended sender without adding other participants" do
        recipient = Fabricate(:user)
        embedded_author = Fabricate(:user, email: "some@one.com")
        address = group.incoming_email
        group.update!(incoming_email: "#{address}|#{sender.email}")
        SiteSetting.forwarded_emails_behaviour = "quote"
        mail = Mail.read_from_string(email(:forwarded_email_1))
        mail.from = "Forwarder <#{sender.email}>"
        mail.to = address
        mail.cc = recipient.email
        Jobs.run_immediately!

        Email::Receiver.new(mail.to_s).process!

        expect(Topic.last.allowed_users).to contain_exactly(sender)
        expect(TopicUser.exists?(topic: Topic.last, user: recipient)).to eq(false)
        expect(TopicUser.exists?(topic: Topic.last, user: embedded_author)).to eq(false)
        expect(
          recipient.notifications.where(notification_type: Notification.types[:private_message]),
        ).to be_empty
        expect(
          embedded_author.notifications.where(
            notification_type: Notification.types[:private_message],
          ),
        ).to be_empty
        expect(Topic.last.first_post.user).to eq(sender)
      end
    end

    context "when a suspended user emails a like command to a group conversation" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "rejects the email without creating a like" do
        staff_post = Fabricate(:post, topic: group_topic)
        key = Fabricate(:post_reply_key, user: sender, post: staff_post)
        mail = Mail.new(incoming_message(to: "reply+#{key.reply_key}@bar.com"))
        mail.body = "+1"

        expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
          Email::Receiver::SuspendedUserError,
        ).and not_change(PostAction, :count)
      end
    end

    context "when a suspended user emails a mute command to a group conversation" do
      before { sender.update!(suspended_till: 1.year.from_now) }

      it "rejects the email without changing notification preferences" do
        sender.user_option.update!(email_messages_level: UserOption.email_level_types[:never])
        TopicUser.change(
          sender.id,
          group_topic.id,
          notification_level: NotificationLevels.all[:watching],
        )
        topic_user = TopicUser.find_by(user: sender, topic: group_topic)
        key = Fabricate(:post_reply_key, user: sender, post: group_post)
        mail = Mail.new(incoming_message(to: "reply+#{key.reply_key}@bar.com"))
        mail.body = "mute"

        expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
          Email::Receiver::SuspendedUserError,
        ).and not_change { topic_user.reload.notification_level }.and not_change {
                      sender.user_option.reload.email_messages_level
                    }
      end
    end

    context "when an inactive user with a group address forwards an active person's email to a category" do
      before { sender.update!(active: false) }

      it "rejects the email without creating a post" do
        SiteSetting.forwarded_emails_behaviour = "quote"
        group.update!(incoming_email: sender.email)
        Fabricate(:user, email: "some@one.com", trust_level: TrustLevel[2])
        mail = Mail.read_from_string(email(:forwarded_email_1))
        mail.from = "Forwarder <#{sender.email}>"
        mail.to = category.email_in

        expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
          Email::Receiver::InactiveUserError,
        ).and not_change(Post, :count)
      end
    end

    context "when an active user forwards an inactive person's email to a category" do
      it "creates the post with the original writer as its author" do
        SiteSetting.forwarded_emails_behaviour = "create_replies"
        sender.update!(trust_level: TrustLevel[2])
        Group.refresh_automatic_groups_for_user!(sender)
        original_author =
          Fabricate(:user, email: "some@one.com", active: false, trust_level: TrustLevel[2])
        mail = Mail.read_from_string(email(:forwarded_email_1))
        mail.from = sender.email
        mail.to = category.email_in

        expect { Email::Receiver.new(mail.to_s).process! }.to change(Topic, :count).by(1)

        expect(Topic.last.first_post.user).to eq(original_author)
        expect(IncomingEmail.last.error).to be_nil
      end
    end

    context "when delivery fails for a suspended staged recipient" do
      fab!(:recipient) do
        Fabricate(:staged, email: "linux-admin@b-s-c.co.jp", suspended_till: 1.year.from_now)
      end
      fab!(:topic) do
        Fabricate(
          :topic,
          archetype: Archetype.private_message,
          category_id: nil,
          user: sender,
          allowed_users: [sender, recipient],
        )
      end
      fab!(:post) { Fabricate(:post, topic: topic, user: sender) }

      before do
        SiteSetting.enable_staged_users = true
        SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
        SiteSetting.reply_by_email_address = "foo+%{reply_key}@discourse.org"
        bounce_key = "14b08c855160d67f2e0c2f8ef36e251e"
        Fabricate(:post_reply_key, reply_key: bounce_key, user: recipient, post: post)
        Fabricate(
          :email_log,
          to_address: recipient.email,
          user: recipient,
          bounce_key: bounce_key,
          post: post,
        )
      end

      it "records the delivery failure as a system whisper" do
        expect { process(:hard_bounce_via_verp) }.to raise_error(
          Email::Receiver::BouncedEmailError,
        ).and change { topic.posts.where(post_type: Post.types[:whisper]).count }.by(1)

        expect(Post.last.user).to eq(Discourse.system_user)
        expect(IncomingEmail.last.error).to eq("Email::Receiver::BouncedEmailError")
      end
    end
  end

  describe "bounces to VERP" do
    let(:bounce_key) { "14b08c855160d67f2e0c2f8ef36e251e" }
    let(:bounce_key_2) { "b542fb5a9bacda6d28cc061d18e4eb83" }
    fab!(:user) { Fabricate(:user, email: "linux-admin@b-s-c.co.jp") }
    let!(:email_log) do
      Fabricate(:email_log, to_address: user.email, user: user, bounce_key: bounce_key)
    end
    let!(:email_log_2) do
      Fabricate(:email_log, to_address: user.email, user: user, bounce_key: bounce_key_2)
    end

    it "deals with soft bounces" do
      expect { process(:soft_bounce_via_verp) }.to raise_error(Email::Receiver::BouncedEmailError)

      email_log.reload
      expect(email_log.bounced).to eq(true)
      expect(email_log.user.user_stat.bounce_score).to eq(SiteSetting.soft_bounce_score)
    end

    it "deals with hard bounces" do
      expect { process(:hard_bounce_via_verp) }.to raise_error(Email::Receiver::BouncedEmailError)

      email_log.reload
      expect(email_log.bounced).to eq(true)
      expect(email_log.user.user_stat.bounce_score).to eq(SiteSetting.hard_bounce_score)

      expect { process(:hard_bounce_via_verp_2) }.to raise_error(Email::Receiver::BouncedEmailError)

      email_log_2.reload
      expect(email_log_2.user.user_stat.bounce_score).to eq(SiteSetting.hard_bounce_score * 2)
      expect(email_log_2.bounced).to eq(true)
    end

    it "works when the final recipient is different" do
      expect { process(:verp_bounce_different_final_recipient) }.to raise_error(
        Email::Receiver::BouncedEmailError,
      )

      email_log.reload
      expect(email_log.bounced).to eq(true)
      expect(email_log.user.user_stat.bounce_score).to eq(SiteSetting.soft_bounce_score)
    end

    it "does not update the bounce score when the bounce key was shared with other recipients" do
      email_log.update!(cc_addresses: "someone@else.com")

      expect { process(:hard_bounce_via_verp) }.to raise_error(Email::Receiver::BouncedEmailError)

      expect(user.user_stat.reload.bounce_score).to eq(0)
    end

    it "does not update the bounce score when the address changed owner since it was sent" do
      email_log.update!(user: Fabricate(:user))

      expect { process(:hard_bounce_via_verp) }.to raise_error(Email::Receiver::BouncedEmailError)

      expect(user.user_stat.reload.bounce_score).to eq(0)
    end

    it "does not update the bounce score without a matching email log" do
      expect { process(:bounced_email) }.to raise_error(Email::Receiver::BouncedEmailError)

      expect(user.user_stat.reload.bounce_score).to eq(0)
    end

    it "sends a system message once they reach the 'bounce_score_threshold'" do
      expect(user.active).to eq(true)

      user.user_stat.bounce_score = SiteSetting.bounce_score_threshold - 1
      user.user_stat.save!

      SystemMessage.expects(:create_from_system_user).with(user, :email_revoked)

      expect { process(:hard_bounce_via_verp) }.to raise_error(Email::Receiver::BouncedEmailError)
    end
  end

  shared_examples "creates topic with forwarded message as quote" do |destination, address|
    it "creates topic with forwarded message as quote" do
      expect { process(:forwarded_email_1) }.to change(Topic, :count)

      topic = Topic.last
      if destination == :category
        expect(topic.category).to eq(Category.where(email_in: address).first)
      else
        expect(topic.archetype).to eq(Archetype.private_message)
        expect(topic.allowed_groups).to eq(Group.where(incoming_email: address))
      end

      post = Post.last

      expect(post.user.email).to eq("ba@bar.com")
      expect(post.raw).to eq(<<~RAW.chomp)
        @team, can you have a look at this email below?

        [quote]
        From: Some One &lt;some@one\\.com&gt;
        To: Ba Bar &lt;ba@bar\\.com&gt;
        Date: Mon, 1 Dec 2016 00:13:37 \\+0100
        Subject: Discoursing much?

        Hello Ba Bar,

        Discoursing much today?

        XoXo
        [/quote]
      RAW
    end
  end

  describe "authentication of group inbox messages" do
    fab!(:group) { Fabricate(:group, incoming_email: "team@bar.com") }
    fab!(:victim) { Fabricate(:user, email: "victim@bar.com") }

    before { SiteSetting.email_in_authserv_id = "mx.example.com" }

    let(:mail) { Mail.new(<<~EMAIL) }
        From: Attacker <attacker@example.com>
        Reply-To: Victim <victim@bar.com>
        X-Original-From: Victim <victim@bar.com>
        Authentication-Results: mx.example.com; dmarc=pass
        To: team@bar.com
        Subject: A message to the support team
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <group-authentication@example.com>
        Content-Type: text/plain; charset=UTF-8

        This message must not be published as the victim.
      EMAIL

    it "rejects a substituted author instead of publishing a private message" do
      expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
        Email::Receiver::AuthenticationFailedError,
      ).and not_change { Topic.count }.and not_change { Post.count }.and not_change {
                          ReviewableQueuedPost.count
                        }
    end

    it "rejects an authentication failure when replying to an existing private message" do
      topic = Fabricate(:group_private_message_topic, user: victim, recipient_group: group)
      post = Fabricate(:post, topic: topic, user: victim)
      Fabricate(
        :incoming_email,
        post: post,
        topic: topic,
        message_id: "original-group-message@example.com",
        from_address: victim.email,
      )
      mail.from = victim.email
      mail[:authentication_results] = "mx.example.com; dmarc=fail"
      mail.in_reply_to = "original-group-message@example.com"

      expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
        Email::Receiver::AuthenticationFailedError,
      ).and not_change { Topic.count }.and not_change { Post.count }
    end

    it "rejects a forwarded private message with a different embedded author" do
      SiteSetting.forwarded_emails_behaviour = "create_replies"
      mail[:reply_to] = nil
      mail[:x_original_from] = nil
      mail.subject = "FW: A message to the support team"
      mail.body = <<~BODY
        From: Victim <victim@bar.com>
        To: Attacker <attacker@example.com>
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Subject: A forwarded message

        This forwarded message must not be published as the victim.
      BODY

      expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
        Email::Receiver::AuthenticationFailedError,
      ).and not_change { Topic.count }.and not_change { Post.count }
    end

    it "records the authentication rejection without emailing the claimed sender" do
      expect { Email::Processor.process!(mail.to_s) }.to not_change { Topic.count }.and not_change {
              Post.count
            }.and not_change { EmailLog.count }

      expect(IncomingEmail.last.error).to eq("Email::Receiver::AuthenticationFailedError")
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "accepts a passing message whose author matches From" do
      mail.from = victim.email

      post = Email::Receiver.new(mail.to_s).process!

      expect(post.user).to eq(victim)
      expect(post.topic).to be_private_message
      expect(post.topic.allowed_groups).to contain_exactly(group)
    end

    def process_with_only_from(from)
      raw_email = mail.to_s.gsub(/^(From|Reply-To|X-Original-From): .*\R/, "")
      Email::Receiver.new("From: #{from}\r\n#{raw_email}").process!
    end

    it "rejects a sender address that is encoded" do
      expect {
        process_with_only_from("=?utf-8?q?victim=40bar.com=2Cx?=@example.com")
      }.to raise_error(Email::Receiver::NoSenderDetectedError).and not_change { Post.count }
    end

    it "rejects a sender address taken from a quoted group name" do
      expect {
        process_with_only_from(%("victim@bar.com, x": attacker@example.com;))
      }.to raise_error(Email::Receiver::NoSenderDetectedError).and not_change { Post.count }
    end

    it "rejects a sender address produced by a mailto rewrite" do
      expect { process_with_only_from("attacker@[mailto:victim@bar.com]") }.to raise_error(
        Email::Receiver::NoSenderDetectedError,
      ).and not_change { Post.count }
    end

    it "rejects a sender address decoded from a malformed header" do
      expect {
        process_with_only_from("=?utf-8?q?victim=40bar.com=2C?= attacker@example.com")
      }.to raise_error(Email::Receiver::NoSenderDetectedError).and not_change { Post.count }
    end

    it "accepts a non ASCII sender address that is written literally" do
      post = process_with_only_from("Jürgen <jürgen@example.com>")

      expect(post.user.email).to eq("jürgen@example.com")
    end

    it "does not create a topic from a forwarded email inside a bounce" do
      SiteSetting.forwarded_emails_behaviour = "create_replies"
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      Fabricate(:staged, email: "attacker@example.com")
      bounce = <<~EMAIL
        From: =?utf-8?q?victim=40bar.com=2Cx?=@example.com
        Authentication-Results: mx.example.com; dmarc=pass
        To: team@bar.com
        Subject: Fwd: A message to the support team
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <forwarded-bounce@example.com>
        MIME-Version: 1.0
        Content-Type: multipart/report; report-type=delivery-status; boundary="report"

        --report
        Content-Type: text/plain; charset=UTF-8

        From: Victim <victim@bar.com>
        To: Attacker <attacker@example.com>
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Subject: A forwarded message

        This forwarded message must not be published as the victim.

        --report
        Content-Type: message/delivery-status

        Reporting-MTA: dns; example.com

        Final-Recipient: rfc822; attacker@example.com
        Action: failed
        Status: 5.1.1

        --report--
      EMAIL

      expect { Email::Receiver.new(bounce).process! }.to raise_error(
        Email::Receiver::BouncedEmailError,
      ).and not_change { Topic.count }
    end

    it "preserves substitute author handling when authentication checks are disabled" do
      SiteSetting.email_in_authserv_id = ""

      post = Email::Receiver.new(mail.to_s).process!

      expect(post.user).to eq(victim)
      expect(post.topic.allowed_groups).to contain_exactly(group)
    end

    it "rejects a substituted author before changing their email preferences" do
      victim.user_option.update!(email_messages_level: UserOption.email_level_types[:never])

      expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
        Email::Receiver::AuthenticationFailedError,
      ).and not_change { victim.user_option.reload.email_messages_level }
    end

    it "rejects a substituted author before creating their attachments" do
      SiteSetting.authorized_extensions = "txt"
      mail.content_type = "multipart/mixed"
      mail.text_part = Mail::Part.new(body: "A message with an attachment.")
      mail.attachments["authentication-audit.txt"] = "An attachment from an unauthenticated sender."

      expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
        Email::Receiver::AuthenticationFailedError,
      ).and not_change { Upload.where(user_id: victim.id).count }
    end

    it "rejects a substituted author before adding them to a group conversation" do
      group.update!(allow_unknown_sender_topic_replies: true)
      topic = Fabricate(:group_private_message_topic, recipient_group: group)
      post = Fabricate(:post, topic: topic)
      Fabricate(
        :incoming_email,
        post: post,
        topic: topic,
        message_id: "original-group-message@example.com",
      )
      mail.in_reply_to = "original-group-message@example.com"

      expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
        Email::Receiver::AuthenticationFailedError,
      ).and not_change { topic.topic_allowed_users.where(user: victim).count }
    end

    it "rejects a substituted author before sending an unsubscribe confirmation" do
      SiteSetting.unsubscribe_via_email = true
      mail.body = "unsubscribe"

      expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
        Email::Receiver::AuthenticationFailedError,
      ).and not_change { UnsubscribeKey.count }.and not_change { EmailLog.count }
    end

    context "with reply commands" do
      fab!(:topic) { Fabricate(:group_private_message_topic, user: victim, recipient_group: group) }
      fab!(:post) { Fabricate(:post, topic: topic) }

      before do
        Fabricate(
          :incoming_email,
          post: post,
          topic: topic,
          message_id: "original-group-message@example.com",
          from_address: victim.email,
        )
        TopicUser.change(victim.id, topic.id, notification_level: NotificationLevels.all[:watching])
        mail.in_reply_to = "original-group-message@example.com"
        mail.body = "mute"
      end

      it "rejects a substituted identity without muting the victim's conversation" do
        topic_user = TopicUser.find_by(user: victim, topic: topic)

        expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
          Email::Receiver::AuthenticationFailedError,
        ).and not_change { topic_user.reload.notification_level }
      end

      it "rejects a substituted identity without creating a like as the victim" do
        mail.body = "+1"

        expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
          Email::Receiver::AuthenticationFailedError,
        ).and not_change { PostAction.count }
      end

      it "rejects a command from a From address that failed authentication" do
        mail.from = victim.email
        mail[:authentication_results] = "mx.example.com; dmarc=fail"
        topic_user = TopicUser.find_by(user: victim, topic: topic)

        expect { Email::Receiver.new(mail.to_s).process! }.to raise_error(
          Email::Receiver::AuthenticationFailedError,
        ).and not_change { topic_user.reload.notification_level }
      end

      it "accepts a mute command when the author matches the passing From address" do
        mail.from = victim.email

        Email::Receiver.new(mail.to_s).process!

        expect(TopicUser.find_by(user: victim, topic: topic).notification_level).to eq(
          NotificationLevels.all[:muted],
        )
      end

      it "accepts a like command when the author matches the passing From address" do
        mail.from = victim.email
        mail.body = "+1"

        expect { Email::Receiver.new(mail.to_s).process! }.to change {
          PostAction.where(
            user: victim,
            post: post,
            post_action_type_id: PostActionType.types[:like],
          ).count
        }.by(1)
      end

      it "preserves command handling when authentication checks are disabled" do
        SiteSetting.email_in_authserv_id = ""

        Email::Receiver.new(mail.to_s).process!

        expect(TopicUser.find_by(user: victim, topic: topic).notification_level).to eq(
          NotificationLevels.all[:muted],
        )
      end
    end
  end

  describe "new message to a group" do
    fab!(:group) { Fabricate(:group, incoming_email: "team@bar.com|meat@bar.com") }

    it "delivers email when the sender's name matches a watched word" do
      SiteSetting.enable_staged_users = true
      Fabricate(:watched_word, word: "*bad*", action: WatchedWord.actions[:block])
      mail = Mail.read_from_string(email(:encoded_display_name))
      mail.from = "Badger <badger@example.com>"

      post = Email::Receiver.new(mail.to_s).process!

      expect(post).to be_persisted
      expect(post.topic.allowed_groups).to include(group)
      expect(post.user).to be_staged
      expect(post.user.email).to eq("badger@example.com")
      expect(UsernameValidator.new(post.user.username).valid_format?).to eq(true)
    end

    it "handles encoded display names" do
      expect { process(:encoded_display_name) }.to change(Topic, :count)

      topic = Topic.last
      expect(topic.title).to eq("I need help")
      expect(topic.private_message?).to eq(true)
      expect(topic.allowed_groups).to include(group)

      user = topic.user
      expect(user.staged).to eq(true)
      expect(user.username).to eq("user1")
      expect(user.name).to eq("Случайная Имя")
    end

    it "handles email with no subject" do
      expect { process(:no_subject) }.to change(Topic, :count)
      expect(Topic.last.title).to eq("This topic needs a title")
    end

    it "bounds the body of posts created without validations" do
      SiteSetting.max_post_length = 100
      body = "This body is long enough to exceed the maximum post length. " * 20
      mail = <<~EMAIL
        From: Someone <someone@example.com>
        To: team@bar.com
        Subject: A very long email
        Date: #{Time.now.rfc2822}
        Content-Type: text/plain; charset=UTF-8

        #{body}
      EMAIL

      post = Email::Receiver.new(mail).process!

      expect(post.raw.length).to be <= SiteSetting.max_post_length
    end

    context "when a recipient address ends with a group address" do
      subject(:invited_addresses) do
        Email::Receiver.new(email_with_recipient).process!
        Topic.last.allowed_users.joins(:user_emails).pluck(:"user_emails.email")
      end

      let(:recipient_address) { "xteam@bar.com" }
      let(:email_with_recipient) do
        email(:cc).sub("To: someone@else.com", "To: someone@else.com, #{recipient_address}")
      end

      before { configure_reply_by_email }

      it "invites the recipient" do
        expect(invited_addresses).to include(recipient_address)
      end
    end

    context "with reply_by_email configured" do
      before { configure_reply_by_email }

      it "invites recipients except incoming and notification addresses" do
        SiteSetting.notification_email = "notifications@example.com"
        message = email(:cc).sub("CC: ", "CC: Notifications@example.com, ")
        expect { Email::Receiver.new(message).process! }.to change(Topic, :count)
        expect(User.find_by_email(SiteSetting.notification_email)).to be_nil

        topic = Topic.last

        emails = topic.allowed_users.joins(:user_emails).pluck(:"user_emails.email")
        expect(emails).to contain_exactly("someone@else.com", "discourse@bar.com", "wat@bar.com")

        expect(topic.topic_users.count).to eq(3)
      end

      it "invites users with a secondary email in the chain" do
        user1 =
          Fabricate(
            :user,
            trust_level: TrustLevel[2],
            user_emails: [
              Fabricate.build(:secondary_email, email: "discourse@bar.com"),
              Fabricate.build(:secondary_email, email: "someone@else.com"),
            ],
            refresh_auto_groups: true,
          )

        user2 =
          Fabricate(
            :user,
            trust_level: TrustLevel[2],
            user_emails: [
              Fabricate.build(:secondary_email, email: "team@bar.com"),
              Fabricate.build(:secondary_email, email: "wat@bar.com"),
            ],
            refresh_auto_groups: true,
          )

        expect { process(:cc) }.to change(Topic, :count)
        expect(Topic.last.allowed_users).to contain_exactly(user1, user2)
      end

      it "cap the number of staged users created per email" do
        SiteSetting.maximum_staged_users_per_email = 1
        expect { process(:cc) }.to change(Topic, :count).by(1).and change(User, :count).by(1)
        expect(Topic.last.ordered_posts[-1].post_type).to eq(Post.types[:moderator_action])
      end

      it "cap the number of staged users existing per email" do
        Fabricate(:user, email: "discourse@bar.com", staged: true) # from
        Fabricate(:user, email: "someone@else.com", staged: true) # to

        SiteSetting.maximum_staged_users_per_email = 1
        expect { process(:cc) }.to change(Topic, :count).and not_change(User, :count)
        expect(Topic.last.ordered_posts[-1].post_type).to eq(Post.types[:moderator_action])
      end

      it "rejects messages with too many recipients" do
        SiteSetting.maximum_recipients_per_new_group_email = 3
        expect { process(:cc) }.to raise_error(Email::Receiver::TooManyRecipientsError)
      end

      it "uses the incoming_email message-id as the new post's outbound_message_id" do
        expect { process(:cc) }.to change(Topic, :count)
        message_id = IncomingEmail.last.message_id
        expect(Topic.last.first_post.outbound_message_id).to eq(message_id)
      end
    end

    describe "reply-to header" do
      before { SiteSetting.block_auto_generated_emails = false }

      it "extracts address and uses it for comparison" do
        expect { process(:reply_to_whitespaces) }.to change(Topic, :count).by(1)
        incoming = IncomingEmail.find_by(message_id: "TXULO4v6YU0TzeL2buFAJNU2MK21c7t4@example.com")
        expect(incoming.from_address).to eq("johndoe@example.com")
        expect(User.last.email).to eq("johndoe@example.com")
      end

      it "handles emails where there is a Reply-To address, using that instead of the from address, if X-Original-From is present" do
        expect { process(:reply_to_different_to_from) }.to change(Topic, :count).by(1)
        incoming = IncomingEmail.find_by(message_id: "3848c3m98r439c348mc349@test.mailinglist.com")
        expect(incoming.from_address).to eq("arthurmorgan@reddeadtest.com")
        expect(User.last.email).to eq("arthurmorgan@reddeadtest.com")
      end

      it "allows for quotes around the display name of the Reply-To address" do
        expect { process(:reply_to_different_to_from_quoted_display_name) }.to change(
          Topic,
          :count,
        ).by(1)
        incoming = IncomingEmail.find_by(message_id: "3848c3m98r439c348mc349@test.mailinglist.com")
        expect(incoming.from_address).to eq("johnmarston@reddeadtest.com")
        expect(User.last.email).to eq("johnmarston@reddeadtest.com")
      end

      it "does not use the reply-to address if an X-Original-From header is not present" do
        expect { process(:reply_to_different_to_from_no_x_original) }.to change(Topic, :count).by(1)
        incoming = IncomingEmail.find_by(message_id: "3848c3m98r439c348mc349@test.mailinglist.com")
        expect(incoming.from_address).to eq("westernsupport@test.mailinglist.com")
        expect(User.last.email).to eq("westernsupport@test.mailinglist.com")
      end

      it "does not use the reply-to address if the X-Original-From header is different from the reply-to address" do
        expect { process(:reply_to_different_to_from_x_original_different) }.to change(
          Topic,
          :count,
        ).by(1)
        incoming = IncomingEmail.find_by(message_id: "3848c3m98r439c348mc349@test.mailinglist.com")
        expect(incoming.from_address).to eq("westernsupport@test.mailinglist.com")
        expect(User.last.email).to eq("westernsupport@test.mailinglist.com")
      end
    end

    describe "when 'find_related_post_with_key' is disabled" do
      before { SiteSetting.find_related_post_with_key = false }

      it "associates email replies using both 'In-Reply-To' and 'References' headers" do
        expect { process(:email_reply_1) }.to change(Topic, :count).by(1) &
          change(Post, :count).by(3) & change(User, :count).by(3)

        topic = Topic.last
        users = User.last(3)
        ordered_posts = topic.ordered_posts
        expect(ordered_posts.size).to eq(3)

        expect(ordered_posts.first.raw).to eq("This is email reply **1**.")

        ordered_posts[1..-1].each do |post|
          expect(post.action_code).to eq("invited_user")
          expect(post.user.email).to eq("one@foo.com")

          expect(users.map(&:username)).to include(post.custom_fields["action_code_who"])
        end

        expect { process(:email_reply_2) }.to change { topic.posts.count }.by(1)
        expect { process(:email_reply_3) }.to change { topic.posts.count }.by(1)
        ordered_posts[1..-1].each(&:trash!)
        expect { process(:email_reply_4) }.to change { topic.posts.count }.by(1)
      end

      describe "replying with various message-id formats using In-Reply-To header" do
        let!(:topic) do
          process(:email_reply_1)
          Topic.last
        end
        let!(:post) { Fabricate(:post, topic: topic) }

        def process_mail_with_message_id(message_id)
          mail_string = <<~EMAIL
          Return-Path: <two@foo.com>
          From: Two <two@foo.com>
          To: one@foo.com
          Subject: RE: Testing email threading
          Date: Fri, 15 Jan 2016 00:12:43 +0100
          Message-ID: <44@foo.bar.mail>
          In-Reply-To: <#{message_id}>
          Mime-Version: 1.0
          Content-Type: text/plain
          Content-Transfer-Encoding: 7bit

          This is email reply testing with Message-ID formats.
          EMAIL
          Email::Receiver.new(mail_string).process!
        end

        it "posts a reply using a message-id in the format discourse/post/POST_ID@HOST" do
          expect {
            process_mail_with_message_id("discourse/post/#{post.id}@test.localhost")
          }.to change { Post.count }.by(1)
          expect(topic.reload.posts.last.raw).to include(
            "This is email reply testing with Message-ID formats",
          )
        end
      end
    end

    it "supports any kind of attachments when 'allow_all_attachments_for_group_messages' is enabled" do
      SiteSetting.allow_all_attachments_for_group_messages = true
      expect { process(:attached_rb_file) }.to change(Topic, :count)

      post = Topic.last.first_post
      upload = post.uploads.first

      expect(post.raw).to include UploadMarkdown.new(upload).to_markdown
    end

    it "reenables user's PM email notifications when user emails new topic to group" do
      user = Fabricate(:user, email: "existing@bar.com")
      user.user_option.update_columns(email_messages_level: UserOption.email_level_types[:never])
      expect { process(:group_existing_user) }.to change(Topic, :count)
      user.reload
      expect(user.user_option.email_messages_level).to eq(UserOption.email_level_types[:always])
    end

    context "with forwarded emails behaviour set to create replies" do
      before do
        Fabricate(:group, incoming_email: "some_group@bar.com")
        SiteSetting.forwarded_emails_behaviour = "create_replies"
      end

      it "handles forwarded emails" do
        expect { process(:forwarded_email_1) }.to change(Topic, :count)

        forwarded_post, last_post = *Post.last(2)

        expect(forwarded_post.user.email).to eq("some@one.com")
        expect(last_post.user.email).to eq("ba@bar.com")

        expect(forwarded_post.raw).to match(/XoXo/)
        expect(last_post.raw).to match(/can you have a look at this email below/)

        expect(last_post.post_type).to eq(Post.types[:regular])
      end

      it "handles weirdly forwarded emails" do
        group.add(Fabricate(:user, email: "ba@bar.com"))
        group.save

        SiteSetting.forwarded_emails_behaviour = "create_replies"
        expect { process(:forwarded_email_2) }.to change(Topic, :count)

        forwarded_post, last_post = *Post.last(2)

        expect(forwarded_post.user.email).to eq("some@one.com")
        expect(last_post.user.email).to eq("ba@bar.com")

        expect(forwarded_post.raw).to match(/XoXo/)
        expect(last_post.raw).to match(/can you have a look at this email below/)

        expect(last_post.post_type).to eq(Post.types[:whisper])
      end

      # Who thought this was a good idea?!
      it "doesn't blow up with localized email headers" do
        expect { process(:forwarded_email_3) }.to change(Topic, :count)
      end

      it "adds a small action post to explain who forwarded the email when the sender didn't write anything" do
        expect { process(:forwarded_email_4) }.to change(Topic, :count)

        forwarded_post, last_post = *Post.last(2)

        expect(forwarded_post.user.email).to eq("some@one.com")
        expect(forwarded_post.raw).to match(/XoXo/)

        expect(last_post.user.email).to eq("ba@bar.com")
        expect(last_post.post_type).to eq(Post.types[:small_action])
        expect(last_post.action_code).to eq("forwarded")
      end
    end

    context "with forwarded emails behaviour set to quote" do
      before { SiteSetting.forwarded_emails_behaviour = "quote" }

      include_examples "creates topic with forwarded message as quote",
                       :group,
                       "team@bar.com|meat@bar.com"
    end

    context "when a reply is sent to a group's email_username" do
      let!(:topic) do
        group.update(email_username: "team@somesmtpaddress.com")
        process(:email_reply_1)
        Topic.last
      end

      it "does not invite the group email_username as a staged user" do
        process(:email_reply_to_group_email_username)
        expect(User.find_by_email("team@somesmtpaddress.com")).to eq(nil)
      end

      it "creates the reply when the sender and referenced message id are known" do
        expect { process(:email_reply_to_group_email_username) }.to change { topic.posts.count }.by(
          1,
        ).and not_change { Topic.count }
      end
    end

    context "when a group forwards an email to its inbox" do
      subject(:author_email) do
        Email::Receiver.new(forwarded_email).process!
        Topic.last.first_post.user.email
      end

      let(:forwarded_email) do
        email(:forwarded_by_group_to_inbox).sub(
          "From: Discourse Team <team@somesmtpaddress.com>",
          "From: #{outer_from}",
        )
      end
      let(:outer_from) { "Discourse Team <#{group_address}>" }
      let(:group_address) { "team@somesmtpaddress.com" }
      let(:stranger_address) { "stranger@evil.example" }
      let(:embedded_sender_address) { "fred@bedrock.com" }

      before do
        group.update!(
          email_username: "team@somesmtpaddress.com",
          incoming_email: "team@somesmtpaddress.com|support+team@bar.com",
          smtp_server: "smtp.test.com",
          smtp_port: 587,
          smtp_ssl_mode: Group.smtp_ssl_modes[:starttls],
          smtp_enabled: true,
        )
      end

      it "does not use the team's address as the from_address; it uses the original sender address" do
        process(:forwarded_by_group_to_inbox)
        topic = Topic.last
        expect(topic.incoming_email.first.to_addresses).to include("support+team@bar.com")
        expect(topic.incoming_email.first.from_address).to eq("fred@bedrock.com")
      end

      context "with forwarded emails behaviour set to create replies" do
        before { SiteSetting.forwarded_emails_behaviour = "create_replies" }

        it "does not use the team's address as the from_address; it uses the original sender address" do
          process(:forwarded_by_group_to_inbox)
          topic = Topic.last
          expect(topic.incoming_email.first.to_addresses).to include("support+team@bar.com")
          expect(topic.incoming_email.first.from_address).to eq("fred@bedrock.com")
        end

        it "does not say the email was forwarded by the original sender, it says the email is forwarded by the group" do
          expect { process(:forwarded_by_group_to_inbox) }.to change {
            User.where(staged: true).count
          }.by(4)
          topic = Topic.last
          forwarded_small_post = topic.ordered_posts.last
          expect(forwarded_small_post.action_code).to eq("forwarded")
          expect(forwarded_small_post.user).to eq(User.find_by_email("team@somesmtpaddress.com"))
        end

        it "keeps track of the cc addresses of the forwarded email and creates staged users for them" do
          expect { process(:forwarded_by_group_to_inbox) }.to change {
            User.where(staged: true).count
          }.by(4)
          topic = Topic.last
          cc_user1 = User.find_by_email("terry@ccland.com")
          cc_user2 = User.find_by_email("don@ccland.com")
          fred_user = User.find_by_email("fred@bedrock.com")
          team_user = User.find_by_email("team@somesmtpaddress.com")
          expect(topic.incoming_email.first.cc_addresses).to eq("terry@ccland.com;don@ccland.com")
          expect(topic.topic_allowed_users.pluck(:user_id)).to match_array(
            [fred_user.id, team_user.id, cc_user1.id, cc_user2.id],
          )
        end

        it "keeps track of the cc addresses of the final forwarded email as well" do
          expect { process(:forwarded_by_group_to_inbox_double_cc) }.to change {
            User.where(staged: true).count
          }.by(5)
          topic = Topic.last
          cc_user1 = User.find_by_email("terry@ccland.com")
          cc_user2 = User.find_by_email("don@ccland.com")
          fred_user = User.find_by_email("fred@bedrock.com")
          team_user = User.find_by_email("team@somesmtpaddress.com")
          someother_user = User.find_by_email("someotherparty@test.com")
          expect(topic.incoming_email.first.cc_addresses).to eq(
            "someotherparty@test.com;terry@ccland.com;don@ccland.com",
          )
          expect(topic.topic_allowed_users.pluck(:user_id)).to match_array(
            [fred_user.id, team_user.id, someother_user.id, cc_user1.id, cc_user2.id],
          )
        end

        context "when staged user for the team email already exists" do
          let!(:staged_team_user) do
            User.create!(
              email: "team@somesmtpaddress.com",
              username: UserNameSuggester.suggest("team@somesmtpaddress.com"),
              name: "team teamson",
              staged: true,
            )
          end

          it "uses that and does not create another staged user" do
            expect { process(:forwarded_by_group_to_inbox) }.to change {
              User.where(staged: true).count
            }.by(3)
            topic = Topic.last
            forwarded_small_post = topic.ordered_posts.last
            expect(forwarded_small_post.action_code).to eq("forwarded")
            expect(forwarded_small_post.user).to eq(staged_team_user)
          end
        end
      end

      context "when the outer sender has the group address in its display name" do
        let(:outer_from) { %("#{group_address}" <#{stranger_address}>) }

        it "attributes the topic to the outer sender" do
          expect(author_email).to eq(stranger_address)
        end
      end

      context "when the outer sender has the group address in a comment" do
        let(:outer_from) { "#{stranger_address} (#{group_address})" }

        it "attributes the topic to the outer sender" do
          expect(author_email).to eq(stranger_address)
        end
      end

      context "when the group address follows the outer sender in the From header" do
        let(:outer_from) { "#{stranger_address}, #{group_address}" }

        it "attributes the topic to the outer sender" do
          expect(author_email).to eq(stranger_address)
        end
      end

      context "when the group address precedes another sender in the From header" do
        let(:outer_from) { "#{group_address}, #{stranger_address}" }

        it "attributes the topic to the group address" do
          expect(author_email).to eq(group_address)
        end
      end

      context "when the outer sender has the group address in a mailto link" do
        let(:outer_from) { "#{stranger_address} <mailto:#{group_address}>" }

        it "rejects the email" do
          expect { author_email }.to raise_error(Email::Receiver::NoSenderDetectedError)
        end
      end

      context "when the outer sender only decodes to the group address" do
        let(:outer_from) { "team@=?utf-8?q?somesmtpaddress=2Ecom?=" }

        it "rejects the email" do
          expect { author_email }.to raise_error(Email::Receiver::NoSenderDetectedError)
        end
      end

      context "when the outer sender decodes to the group address with an unreadable name" do
        let(:outer_from) { "=?utf-8?q?a=0Ab?= <team@=?utf-8?q?somesmtpaddress=2Ecom?=>" }

        it "rejects the email" do
          expect { author_email }.to raise_error(Email::Receiver::NoSenderDetectedError)
        end
      end

      context "when the domain of the outer sender starts with the group address" do
        let(:outer_from) { "#{group_address}.evil.example" }

        it "attributes the topic to the outer sender" do
          expect(author_email).to eq(outer_from)
        end
      end

      context "when the address of the outer sender ends with the group address" do
        let(:outer_from) { "x#{group_address}" }

        it "attributes the topic to the outer sender" do
          expect(author_email).to eq(outer_from)
        end
      end

      context "when the outer sender is the group address in a different case" do
        let(:outer_from) { "Discourse Team <Team@SomeSmtpAddress.COM>" }

        it "attributes the topic to the embedded sender" do
          expect(author_email).to eq(embedded_sender_address)
        end
      end

      context "when the outer sender matches only the email_username of the group" do
        before { group.update!(incoming_email: "support+team@bar.com") }

        it "attributes the topic to the embedded sender" do
          expect(author_email).to eq(embedded_sender_address)
        end
      end

      context "when the outer sender matches only an incoming email of the group" do
        before { group.update!(email_username: "other@somesmtpaddress.com") }

        it "attributes the topic to the embedded sender" do
          expect(author_email).to eq(embedded_sender_address)
        end
      end

      context "when the destination is a category that rejects strangers" do
        subject(:process_email) { Email::Receiver.new(forwarded_email).process! }

        fab!(:category) do
          Fabricate(:category, email_in: "category@foo.com", email_in_allow_strangers: false)
        end
        fab!(:trusted_embedded_sender) do
          Fabricate(:user, email: "fred@bedrock.com", trust_level: 2)
        end

        let(:forwarded_email) do
          super().sub("To: support+team@bar.com", "To: #{category.email_in}")
        end

        context "when a stranger has the group address in its display name" do
          let(:outer_from) { %("#{group_address}" <#{stranger_address}>) }

          it "rejects the email" do
            expect { process_email }.to raise_error(Email::Receiver::StrangersNotAllowedError)
          end
        end

        context "when the outer sender is the group address" do
          it "creates a topic by the embedded sender" do
            expect { process_email }.to change {
              category.topics.where(user: trusted_embedded_sender).count
            }.by(1)
          end
        end
      end
    end

    context "when emailing a group by email_username and following reply flow" do
      let!(:original_inbound_email_topic) do
        group.update!(
          email_username: "team@somesmtpaddress.com",
          incoming_email: "team@somesmtpaddress.com|suppor+team@bar.com",
          smtp_server: "smtp.test.com",
          smtp_port: 587,
          smtp_ssl_mode: Group.smtp_ssl_modes[:starttls],
          smtp_enabled: true,
        )
        process(:email_to_group_email_username_1)
        Topic.last
      end

      fab!(:user_in_group) do
        u = Fabricate(:user)
        Fabricate(:group_user, user: u, group: group)
        u
      end

      before do
        NotificationEmailer.enable
        SiteSetting.disallow_reply_by_email_after_days = 10_000
        Jobs.run_immediately!
      end

      def reply_as_group_user
        group_post =
          PostCreator.create(
            user_in_group,
            raw: "Thanks for your request. Please try to restart.",
            topic_id: original_inbound_email_topic.id,
          )
        email_log = EmailLog.last
        [email_log, group_post]
      end

      it "the inbound processed email creates an incoming email and topic record correctly, and adds the group to the topic" do
        incoming = IncomingEmail.find_by(topic: original_inbound_email_topic)
        user = User.find_by_email("two@foo.com")
        expect(original_inbound_email_topic.topic_allowed_users.first.user_id).to eq(user.id)
        expect(original_inbound_email_topic.topic_allowed_groups.first.group_id).to eq(group.id)
        expect(incoming.to_addresses).to eq("team@somesmtpaddress.com")
        expect(incoming.from_address).to eq("two@foo.com")
        expect(incoming.message_id).to eq("u4w8c9r4y984yh98r3h69873@foo.bar.mail")
      end

      it "creates an EmailLog when someone from the group replies, and does not create an IncomingEmail record for the reply" do
        email_log, group_post = reply_as_group_user
        expect(email_log.message_id).to eq("discourse/post/#{group_post.id}@test.localhost")
        expect(email_log.to_address).to eq("two@foo.com")
        expect(email_log.email_type).to eq("user_private_message")
        expect(email_log.post_id).to eq(group_post.id)
        expect(IncomingEmail.exists?(post_id: group_post.id)).to eq(false)
      end

      it "processes a reply from the OP user to the group SMTP username, linking the reply_to_post_number correctly by matching in_reply_to to the email log" do
        email_log, group_post = reply_as_group_user

        reply_email = email(:email_to_group_email_username_2)
        reply_email.gsub!("MESSAGE_ID_REPLY_TO", email_log.message_id)
        expect { Email::Receiver.new(reply_email).process! }.to not_change {
          Topic.count
        }.and change { Post.count }.by(1)

        reply_post = Post.last
        expect(reply_post.reply_to_user).to eq(user_in_group)
        expect(reply_post.reply_to_post_number).to eq(group_post.post_number)
      end

      it "handles multiple message IDs in the in_reply_to header by only using the first one" do
        email_log, group_post = reply_as_group_user

        reply_email = email(:email_to_group_email_username_3)
        reply_email.gsub!(
          "MESSAGE_ID_REPLY_TO",
          "<#{email_log.message_id}> <test/message/id@discourse.com>",
        )
        expect { Email::Receiver.new(reply_email).process! }.to not_change {
          Topic.count
        }.and change { Post.count }.by(1)

        reply_post = Post.last
        expect(reply_post.reply_to_user).to eq(user_in_group)
        expect(reply_post.reply_to_post_number).to eq(group_post.post_number)
      end

      it "processes the reply from the user as a brand new topic if they have replied from a different address (e.g. auto forward) and allow_unknown_sender_topic_replies is disabled" do
        email_log, _group_post = reply_as_group_user

        reply_email = email(:email_to_group_email_username_2_as_unknown_sender)
        reply_email.gsub!("MESSAGE_ID_REPLY_TO", email_log.message_id)
        expect { Email::Receiver.new(reply_email).process! }.to change { Topic.count }.by(
          1,
        ).and change { Post.count }.by(1)

        reply_post = Post.last
        expect(reply_post.topic_id).not_to eq(original_inbound_email_topic.id)
      end

      it "processes the reply from the user as a reply if they have replied from a different address (e.g. auto forward) and allow_unknown_sender_topic_replies is enabled" do
        group.update!(allow_unknown_sender_topic_replies: true)
        email_log, _group_post = reply_as_group_user

        reply_email = email(:email_to_group_email_username_2_as_unknown_sender)
        reply_email.gsub!("MESSAGE_ID_REPLY_TO", email_log.message_id)
        expect { Email::Receiver.new(reply_email).process! }.to not_change {
          Topic.count
        }.and change { Post.count }.by(1)

        reply_post = Post.last
        expect(reply_post.topic_id).to eq(original_inbound_email_topic.id)
      end

      it "creates a new topic with a reference back to the original if replying to a too old topic" do
        SiteSetting.disallow_reply_by_email_after_days = 2
        email_log, group_post = reply_as_group_user

        group_post.update(created_at: 10.days.ago)
        group_post.topic.update(created_at: 10.days.ago)

        reply_email = email(:email_to_group_email_username_2)
        reply_email.gsub!("MESSAGE_ID_REPLY_TO", email_log.message_id)
        expect { Email::Receiver.new(reply_email).process! }.to change { Topic.count }.by(
          1,
        ).and change { Post.count }.by(1)

        reply_post = Post.last
        new_topic = Topic.last

        expect(reply_post.topic).to eq(new_topic)
        expect(reply_post.raw).to include(
          I18n.t(
            "emails.incoming.continuing_old_discussion",
            url: group_post.topic.url,
            title: group_post.topic.title,
            count: SiteSetting.disallow_reply_by_email_after_days,
          ),
        )
      end

      it "does not reference a too old topic the sender cannot see" do
        SiteSetting.disallow_reply_by_email_after_days = 2
        group.update!(allow_unknown_sender_topic_replies: true)

        old_post =
          Fabricate(
            :group_private_message_post,
            recipients: group,
            user: Fabricate(:user, email: "customer@example.com"),
            raw: "Confidential conversation",
            created_at: 10.days.ago,
          )
        old_post.topic.update_columns(
          title: "Refund for the cancelled order SECRET42",
          created_at: 10.days.ago,
        )
        old_post.update_columns(created_at: 10.days.ago)
        Fabricate(
          :incoming_email,
          post: old_post,
          topic: old_post.topic,
          user: old_post.user,
          from_address: group.email_username,
          to_addresses: old_post.user.email,
          message_id: "discourse/post/#{old_post.id}@#{Discourse.current_hostname}",
          created_via: IncomingEmail.created_via_types[:group_smtp],
        )

        mail = <<~MAIL
          From: outsider@example.com
          To: team@somesmtpaddress.com
          Subject: Hello
          Date: #{Time.current.rfc2822}
          Message-ID: <outsider-probe@example.com>
          References: <discourse/post/#{old_post.id}@#{Discourse.current_hostname}>
          Content-Type: text/plain; charset=UTF-8

          Hello, is anybody there?
        MAIL

        expect { Email::Receiver.new(mail).process! }.to change { Topic.count }.by(1)

        expect(Post.last.topic_id).not_to eq(old_post.topic_id)
        expect(Post.last.raw).not_to include(old_post.topic.title)
        expect(Post.last.raw).not_to include(old_post.topic.url)
      end

      it "references a too old topic to a recipient who can already see it" do
        SiteSetting.disallow_reply_by_email_after_days = 2
        email_log, group_post = reply_as_group_user

        group_post.update(created_at: 10.days.ago)
        group_post.topic.update(created_at: 10.days.ago)

        reply_email = email(:email_to_group_email_username_2)
        reply_email.gsub!("MESSAGE_ID_REPLY_TO", email_log.message_id)
        reply_email.sub!(
          "To: team@somesmtpaddress.com",
          "To: team@somesmtpaddress.com\nCc: #{user_in_group.email}",
        )

        expect { Email::Receiver.new(reply_email).process! }.to change { Topic.count }.by(1)

        expect(Post.last.raw).to include(
          I18n.t(
            "emails.incoming.continuing_old_discussion",
            url: group_post.topic.url,
            title: group_post.topic.title,
            count: SiteSetting.disallow_reply_by_email_after_days,
          ),
        )
      end

      it "does not reference a too old topic to a forwarded email's cc recipient who cannot see it" do
        SiteSetting.disallow_reply_by_email_after_days = 2
        email_log, group_post = reply_as_group_user

        group_post.update(created_at: 10.days.ago)
        group_post.topic.update(created_at: 10.days.ago)

        reply_email = <<~MAIL
          From: Two <two@foo.com>
          To: team@somesmtpaddress.com
          Subject: Fwd: Full email group username flow
          Date: #{Time.current.rfc2822}
          Message-ID: <forwarded-reply@foo.bar.mail>
          In-Reply-To: <#{email_log.message_id}>
          References: <#{email_log.message_id}>
          Content-Type: text/plain; charset=UTF-8

          Can you take a look?

          From: Two <two@foo.com>
          To: team@somesmtpaddress.com
          Cc: colleague@example.com
          Subject: Full email group username flow

          Hey thanks for the suggestion, it didn't work.
        MAIL

        expect { Email::Receiver.new(reply_email).process! }.to change { Topic.count }.by(1)

        colleague = User.find_by_email("colleague@example.com")
        expect(colleague).to be_present

        reply_post = IncomingEmail.find_by!(message_id: "forwarded-reply@foo.bar.mail").post
        expect(reply_post.topic.topic_allowed_users.where(user_id: colleague.id)).to exist
        expect(reply_post.raw).not_to include(group_post.topic.url)
        expect(reply_post.raw).not_to include(
          I18n.t(
            "emails.incoming.continuing_old_discussion",
            url: group_post.topic.url,
            title: group_post.topic.title,
            count: SiteSetting.disallow_reply_by_email_after_days,
          ),
        )
      end
    end

    context "when message sent to a group has no key and find_related_post_with_key is enabled" do
      let!(:topic) do
        process(:email_reply_1)
        Topic.last
      end

      it "creates a reply when the sender and referenced message id are known" do
        expect { process(:email_reply_2) }.to change { topic.posts.count }.by(1).and not_change {
                Topic.count
              }
      end

      it "creates a new topic when the sender is not known and the group does not allow unknown senders to reply to topics" do
        IncomingEmail.where(message_id: "34@foo.bar.mail").update(cc_addresses: "three@foo.com")
        group.update(allow_unknown_sender_topic_replies: false)
        expect { process(:email_reply_2) }.to not_change { topic.posts.count }.and change {
                Topic.count
              }.by(1)
      end

      it "creates a new topic when the referenced message id is not known" do
        IncomingEmail.where(message_id: "34@foo.bar.mail").update(message_id: "99@foo.bar.mail")
        expect { process(:email_reply_2) }.to not_change { topic.posts.count }.and change {
                Topic.count
              }.by(1)
      end

      it "includes the sender on the topic when the message id is known, the sender is not known, and the group allows unknown senders to reply to topics" do
        IncomingEmail.where(message_id: "34@foo.bar.mail").update(cc_addresses: "three@foo.com")
        group.update(allow_unknown_sender_topic_replies: true)
        expect { process(:email_reply_2) }.to change { topic.posts.count }.by(1).and not_change {
                Topic.count
              }
      end

      context "when the sender is not in the topic allowed users" do
        before do
          user = User.find_by_email("two@foo.com")
          topic.topic_allowed_users.find_by(user: user).destroy
        end

        it "adds them to the topic at the same time" do
          IncomingEmail.where(message_id: "34@foo.bar.mail").update(cc_addresses: "three@foo.com")
          group.update(allow_unknown_sender_topic_replies: true)
          expect { process(:email_reply_2) }.to change { topic.posts.count }.by(1).and not_change {
                  Topic.count
                }
        end
      end
    end

    context "when the referenced message belongs to another group's private message" do
      fab!(:other_group) { Fabricate(:group, allow_unknown_sender_topic_replies: false) }
      fab!(:sender) { Fabricate(:user, email: "sender@foo.com") }
      fab!(:other_group_post) do
        Fabricate(
          :group_private_message_post,
          recipients: other_group,
          raw: "Confidential conversation",
        )
      end

      let(:message_id) { "discourse/post/#{other_group_post.id}@#{Discourse.current_hostname}" }

      before { group.update!(allow_unknown_sender_topic_replies: true) }

      def reply_to_referenced_message(message_id)
        <<~MAIL
          From: #{sender.email}
          To: team@bar.com
          Subject: Re: Support request
          Date: #{Time.current.rfc2822}
          Message-ID: <outside-reply@example.com>
          In-Reply-To: <#{message_id}>
          Content-Type: text/plain; charset=UTF-8

          This reply references another group's conversation.
        MAIL
      end

      it "starts a new topic in the receiving group for an IncomingEmail reference" do
        Fabricate(
          :incoming_email,
          post: other_group_post,
          topic: other_group_post.topic,
          message_id: message_id,
          created_via: IncomingEmail.created_via_types[:group_smtp],
        )

        expect { Email::Receiver.new(reply_to_referenced_message(message_id)).process! }.to change {
          Topic.count
        }.by(1).and change { Post.count }.by(1)

        expect(Topic.last.allowed_groups).to contain_exactly(group)
        expect(Topic.last.posts.first.user).to eq(sender)
        expect(other_group_post.topic.topic_allowed_users.exists?(user_id: sender.id)).to eq(false)
        expect(other_group_post.topic.posts.count).to eq(1)
      end

      it "starts a new topic in the receiving group for an EmailLog reference" do
        Fabricate(
          :email_log,
          user: sender,
          post: other_group_post,
          topic_id: other_group_post.topic_id,
          message_id: message_id,
          to_address: sender.email,
          email_type: "user_private_message",
        )

        expect { Email::Receiver.new(reply_to_referenced_message(message_id)).process! }.to change {
          Topic.count
        }.by(1).and change { Post.count }.by(1)

        expect(Topic.last.allowed_groups).to contain_exactly(group)
        expect(other_group_post.topic.topic_allowed_users.exists?(user_id: sender.id)).to eq(false)
        expect(other_group_post.topic.posts.count).to eq(1)
      end

      it "threads the reply when the topic is also allowed to the receiving group" do
        other_group_post.topic.topic_allowed_groups.create!(group: group)
        Fabricate(
          :incoming_email,
          post: other_group_post,
          topic: other_group_post.topic,
          message_id: message_id,
          created_via: IncomingEmail.created_via_types[:group_smtp],
        )

        expect {
          Email::Receiver.new(reply_to_referenced_message(message_id)).process!
        }.to not_change { Topic.count }.and change { Post.count }.by(1)

        expect(other_group_post.topic.posts.count).to eq(2)
        expect(other_group_post.topic.topic_allowed_users.exists?(user_id: sender.id)).to eq(true)
      end
    end
  end

  describe "new topic in a category" do
    fab!(:category) do
      Fabricate(
        :category,
        email_in: "category@bar.com|category@foo.com",
        email_in_allow_strangers: false,
      )
    end

    it "raises a StrangersNotAllowedError when 'email_in_allow_strangers' is disabled" do
      expect { process(:new_user) }.to raise_error(Email::Receiver::StrangersNotAllowedError)
    end

    it "bounds the body of posts from staged users" do
      SiteSetting.max_post_length = 100
      category.update_columns(email_in_allow_strangers: true)
      body = "This body is long enough to exceed the maximum post length. " * 20
      mail = <<~EMAIL
        From: Someone <someone@example.com>
        To: category@bar.com
        Subject: A very long email
        Date: #{Time.now.rfc2822}
        Content-Type: text/plain; charset=UTF-8

        #{body}
      EMAIL

      post = Email::Receiver.new(mail).process!

      expect(post.raw.length).to be <= SiteSetting.max_post_length
    end

    it "rejects oversized posts from users that require validation" do
      SiteSetting.max_post_length = 100
      Fabricate(
        :user,
        email: "existing@bar.com",
        trust_level: TrustLevel[2],
        refresh_auto_groups: true,
      )
      body = "This body is long enough to exceed the maximum post length. " * 20
      mail = <<~EMAIL
        From: existing@bar.com
        To: category@bar.com
        Subject: A very long email
        Date: #{Time.now.rfc2822}
        Content-Type: text/plain; charset=UTF-8

        #{body}
      EMAIL

      expect { Email::Receiver.new(mail).process! }.to raise_error(Email::Receiver::InvalidPost)
    end

    it "raises an InsufficientTrustLevelError when user's trust level isn't enough" do
      Fabricate(:user, email: "existing@bar.com", trust_level: TrustLevel[3])
      SiteSetting.email_in_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
      expect { process(:existing_user) }.to raise_error(
        Email::Receiver::InsufficientTrustLevelError,
      )
    end

    it "publishes the topic_created event with incoming addresses" do
      handler_calls = 0
      handler =
        proc do |topic|
          expect(topic.incoming_email_addresses).to contain_exactly(
            "discourse@bar.com",
            "category@foo.com",
          )
          handler_calls += 1
        end

      DiscourseEvent.on(:topic_created, &handler)

      user =
        Fabricate(
          :user,
          email: "existing@bar.com",
          trust_level: TrustLevel[2],
          refresh_auto_groups: true,
        )
      group = Fabricate(:group)

      group.add(user)
      group.save

      category.set_permissions(group => :create_post)
      category.save!

      # raises an InvalidAccess when the user doesn't have the privileges to create a topic
      expect { process(:existing_user) }.to raise_error(Discourse::InvalidAccess)

      category.update_columns(email_in_allow_strangers: true)

      # allows new user to create a topic
      expect { process(:new_user) }.to change(Topic, :count)

      DiscourseEvent.off(:topic_created, &handler)
      expect(handler_calls).to eq(1)
    end

    context "with spam and Authentication-Results headers" do
      fab!(:user) do
        Fabricate(
          :user,
          email: "existing@bar.com",
          trust_level: TrustLevel[2],
          refresh_auto_groups: true,
        )
      end

      let(:dmarc_pass_email) { <<~EMAIL }
          Return-Path: <existing@bar.com>
          Authentication-Results: example.com; dmarc=pass
          From: Foo Bar <existing@bar.com>
          To: category@bar.com
          Subject: This is a topic from an existing user
          Date: Fri, 15 Jan 2016 00:12:43 +0100
          Message-ID: <dmarc-pass@foo.bar.mail>
          Mime-Version: 1.0
          Content-Type: text/plain; charset=UTF-8
          Content-Transfer-Encoding: quoted-printable

          Hey, this is a topic from an existing user ;)
        EMAIL

      let(:dmarc_pass_other_from_email) { <<~EMAIL }
          Return-Path: <westernsupport@test.mailinglist.com>
          Authentication-Results: example.com; dmarc=pass
          From: Western Support <westernsupport@test.mailinglist.com>
          Reply-To: Foo Bar <existing@bar.com>
          X-Original-From: Foo Bar <existing@bar.com>
          To: category@bar.com
          Subject: This is a topic from an existing user
          Date: Fri, 15 Jan 2016 00:12:43 +0100
          Message-ID: <dmarc-pass-other-from@test.mailinglist.com>
          Mime-Version: 1.0
          Content-Type: text/plain; charset=UTF-8

          Hey, this is a topic from an existing user ;)
        EMAIL

      let(:forwarded_dmarc_pass_email) { <<~EMAIL }
          Return-Path: <existing@bar.com>
          Authentication-Results: example.com; dmarc=pass
          From: Foo Bar <existing@bar.com>
          To: category@bar.com
          Subject: FW: This is a topic from another user
          Date: Fri, 15 Jan 2016 00:12:43 +0100
          Message-ID: <dmarc-pass-forwarded@foo.bar.mail>
          Mime-Version: 1.0
          Content-Type: text/plain; charset=UTF-8

          Can you have a look at this email below?

          From: Victim User <victim@bar.com>
          To: Foo Bar <existing@bar.com>
          Date: Mon, 1 Dec 2016 00:13:37 +0100
          Subject: Discoursing much?

          Hey, this is a topic from an existing user ;)
        EMAIL

      let(:forwarded_dmarc_pass_same_sender_email) { <<~EMAIL }
          Return-Path: <existing@bar.com>
          Authentication-Results: example.com; dmarc=pass
          From: Foo Bar <existing@bar.com>
          To: category@bar.com
          Subject: FW: This is a topic from an existing user
          Date: Fri, 15 Jan 2016 00:12:43 +0100
          Message-ID: <dmarc-pass-forwarded-same-sender@foo.bar.mail>
          Mime-Version: 1.0
          Content-Type: text/plain; charset=UTF-8

          Can you have a look at this email below?

          From: Foo Bar <existing@bar.com>
          To: Foo Bar <existing@bar.com>
          Date: Mon, 1 Dec 2016 00:13:37 +0100
          Subject: Discoursing much?

          Hey, this is a topic from an existing user ;)
        EMAIL

      it "creates visible topic for ham" do
        SiteSetting.email_in_spam_header = "none"

        expect { process(:existing_user) }.to change { Topic.count }.by(1)

        expect(Topic.last.visible).to eq(true)
        expect(Post.last).to have_attributes(hidden: false, hidden_at: nil, hidden_reason_id: nil)
      end

      shared_examples "moderating email identified as spam" do |header:, fixture:|
        it "queues the post and silences the sender" do
          SiteSetting.email_in_spam_header = header

          expect { process(fixture) }.to change { ReviewableQueuedPost.count }.by(1)
          expect(user.reload.silenced?).to be(true)
        end
      end

      context "with the X-Spam-Flag header" do
        include_examples "moderating email identified as spam",
                         header: "X-Spam-Flag",
                         fixture: :spam_x_spam_flag
      end

      context "with the X-Spam-Status header" do
        include_examples "moderating email identified as spam",
                         header: "X-Spam-Status",
                         fixture: :spam_x_spam_status
      end

      context "with the X-SES-Spam-Verdict header" do
        include_examples "moderating email identified as spam",
                         header: "X-SES-Spam-Verdict",
                         fixture: :spam_x_ses_spam_verdict
      end

      it "enqueues the post for a failed Authentication-Results header" do
        SiteSetting.email_in_authserv_id = "example.com"

        expect { process(:dmarc_fail) }.to change { ReviewableQueuedPost.count }.by(1)
        expect(user.reload.silenced?).to be(false)
      end

      it "creates the topic for a passing Authentication-Results header" do
        SiteSetting.email_in_authserv_id = "example.com"

        expect { Email::Receiver.new(dmarc_pass_email).process! }.to change { Topic.count }.by(1)
        expect(Topic.last.user).to eq(user)
      end

      it "enqueues the post when the sender address is taken from a header the Authentication-Results verdict does not cover" do
        SiteSetting.email_in_authserv_id = "example.com"

        expect { Email::Receiver.new(dmarc_pass_other_from_email).process! }.to change {
          ReviewableQueuedPost.count
        }.by(1).and not_change { Topic.count }
        expect(IncomingEmail.last.from_address).to eq("existing@bar.com")
      end

      context "with forwarded emails behaviour set to create replies" do
        fab!(:other_user) do
          Fabricate(
            :user,
            email: "victim@bar.com",
            trust_level: TrustLevel[2],
            refresh_auto_groups: true,
          )
        end

        before do
          SiteSetting.email_in_authserv_id = "example.com"
          SiteSetting.forwarded_emails_behaviour = "create_replies"
        end

        it "enqueues a forwarded topic authored by an address the Authentication-Results verdict does not cover" do
          expect { Email::Receiver.new(forwarded_dmarc_pass_email).process! }.to change {
            ReviewableQueuedPost.count
          }.by(1).and not_change { Topic.count }

          expect(ReviewableQueuedPost.last.target_created_by).to eq(other_user)
        end

        it "creates the forwarded topic when the embedded sender matches the authenticated from address" do
          expect {
            Email::Receiver.new(forwarded_dmarc_pass_same_sender_email).process!
          }.to change { Topic.count }.by(1)

          expect(Topic.last.user).to eq(user)
        end
      end

      it "enqueues the post when evaluating the Authentication-Results header fails" do
        Email::AuthenticationResults.any_instance.stubs(:action).raises(StandardError)
        Discourse.expects(:warn_exception).once

        expect { process(:existing_user) }.to change { ReviewableQueuedPost.count }.by(1)
      end
    end

    it "adds the 'elided' part of the original message when always_show_trimmed_content is enabled" do
      SiteSetting.always_show_trimmed_content = true

      Fabricate(
        :user,
        email: "existing@bar.com",
        trust_level: TrustLevel[2],
        refresh_auto_groups: true,
      )
      expect { process(:forwarded_email_to_category) }.to change { Topic.count }.by(1) # Topic created

      new_post, = Post.last
      expect(new_post.raw).to include(
        "Hi everyone, can you have a look at the email below?",
        "<summary title='Show trimmed content'>&#183;&#183;&#183;</summary>",
        "Discoursing much today?",
      )
    end

    it "works when approving is enabled" do
      SiteSetting.approve_unless_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]

      Fabricate(:user, email: "tl3@bar.com", trust_level: TrustLevel[3])
      Fabricate(:user, email: "tl4@bar.com", trust_level: TrustLevel[4])

      category.set_permissions(Group[:trust_level_4] => :full)
      category.save!

      expect { process(:tl3_user) }.to raise_error(Email::Receiver::InvalidPost)
      expect { process(:tl4_user) }.to change(Topic, :count)
    end

    it "ignores by case-insensitive title (single)" do
      SiteSetting.ignore_by_title = "[auto generated]"
      expect { process(:auto_generated_subject) }.to_not change(Topic, :count)
    end

    it "does not treat ignore_by_title as a regex" do
      SiteSetting.ignore_by_title = "[auto generated]"
      expect { process(:ignored) }.to raise_error(Email::Receiver::StrangersNotAllowedError)
    end

    it "ignores by case-insensitive title (multiple)" do
      SiteSetting.ignore_by_title = "not_the_ignored_string|foo|not_the_other_ignored_string"
      expect { process(:ignored) }.to_not change(Topic, :count)
    end

    it "ignores by case-insensitive title (regex)" do
      SiteSetting.ignore_by_title_regex = "t[ah]is.is"
      expect { process(:ignored) }.to_not change(Topic, :count)
    end

    it "associates email from a secondary address with user" do
      user =
        Fabricate(
          :user,
          trust_level: TrustLevel[2],
          user_emails: [Fabricate.build(:secondary_email, email: "existing@bar.com")],
          refresh_auto_groups: true,
        )

      expect { process(:existing_user) }.to change(Topic, :count).by(1)

      topic = Topic.last

      expect(topic.posts.last.raw).to eq("Hey, this is a topic from an existing user ;)")

      expect(topic.user).to eq(user)
    end
  end

  describe "reply to a category email address" do
    fab!(:category) { Fabricate(:category, email_in: "category@example.com") }
    fab!(:user1) do
      Fabricate(
        :user,
        email: "discourse@foo.com",
        refresh_auto_groups: true,
        trust_level: TrustLevel[2],
      )
    end
    fab!(:user2) do
      Fabricate(
        :user,
        email: "discourse@bar.com",
        refresh_auto_groups: true,
        trust_level: TrustLevel[2],
      )
    end
    fab!(:topic) { create_topic(category: category, user: user1) }
    let(:post) { create_post(topic: topic, user: user1) }
    let(:reply_email) do
      email(:reply_to_category_address)
        .gsub("SUBJECT", "Re: #{topic.title}")
        .gsub("REFERENCE", "<discourse/post/#{post.id}@#{Discourse.current_hostname}>")
        .gsub("DATE", Time.now.to_s)
    end

    it "works when reply_by_email is enabled" do
      configure_reply_by_email
      expect { Email::Receiver.new(reply_email).process! }.to change { topic.posts.count }
    end

    it "works when reply_by_email is enabled and the category mirrors a mailing list" do
      configure_reply_by_email
      category.update!(mailinglist_mirror: true)
      expect { Email::Receiver.new(reply_email).process! }.to change { topic.posts.count }
    end

    it "works when the category mirrors a mailing list" do
      category.update!(mailinglist_mirror: true)
      expect { Email::Receiver.new(reply_email).process! }.to change { topic.posts.count }
    end

    it "does not create a reply" do
      expect { Email::Receiver.new(reply_email).process! }.to raise_error(
        Email::Receiver::ReplyNotAllowedError,
      )
    end
  end

  describe "new topic in a category that allows strangers" do
    fab!(:category) do
      Fabricate(
        :category,
        email_in: "category@bar.com|category@foo.com",
        email_in_allow_strangers: true,
      )
    end

    it "lets an email in from a stranger" do
      expect { process(:new_user) }.to change(Topic, :count)
    end

    it "queues an email with media from a stranger for review" do
      SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:trust_level_1]

      expect { process(:new_user_with_media) }.to change(ReviewableQueuedPost, :count).by(1)

      reviewable = ReviewableQueuedPost.order(:id).last
      expect(reviewable.reviewable_scores.first.reason).to eq("contains_media")
    end

    it "does not queue an email with media from a staged stranger when logged-in users skip media review" do
      SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:logged_in_users]

      expect { process(:new_user_with_media) }.to change(Topic, :count).by(1).and not_change(
              ReviewableQueuedPost,
              :count,
            )

      user = User.find_by_email("discourse@bar.com")
      expect(user).to be_staged
    end

    it "raises an UserNotFoundError if enable_staged_users is false " do
      SiteSetting.enable_staged_users = false
      expect { process(:new_user) }.to raise_error(Email::Receiver::UserNotFoundError)
    end

    it "uses system user if enable_staged_users is false and fallback_to_system_user_for_category_emails is true" do
      SiteSetting.enable_staged_users = false
      SiteSetting.email_in_allow_system_user_fallback = true
      expect { process(:new_user) }.to change(Topic, :count)
      expect(Topic.last.user).to eq(Discourse.system_user)
    end

    it "lets an email in from a high-TL user" do
      Fabricate(:user, email: "tl4@bar.com", trust_level: TrustLevel[4])
      expect { process(:tl4_user) }.to change(Topic, :count)
    end

    it "fails on email from a low-TL user" do
      SiteSetting.email_in_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
      Fabricate(:user, email: "tl3@bar.com", trust_level: TrustLevel[3])
      expect { process(:tl3_user) }.to raise_error(Email::Receiver::InsufficientTrustLevelError)
    end

    context "when the sender's address is an alias of a registered address" do
      before { Fabricate(:user, email: "dis.course@bar.com") }

      it "raises an EmailAliasNotAllowed if normalize_emails is enabled" do
        SiteSetting.normalize_emails = true

        expect { process(:new_user) }.to raise_error(Email::Receiver::EmailAliasNotAllowed)
        expect(IncomingEmail.last.error).to eq("Email::Receiver::EmailAliasNotAllowed")
      end

      it "stages a new user if normalize_emails is disabled" do
        SiteSetting.normalize_emails = false

        expect { process(:new_user) }.to change(Topic, :count)
        expect(Topic.last.user.email).to eq("discourse@bar.com")
      end
    end
  end

  describe "HTML email with many line breaks inside inline elements" do
    fab!(:category) do
      Fabricate(:category, email_in: "category@bar.com", email_in_allow_strangers: true)
    end

    def raw_html_email(html)
      <<~EMAIL
        Return-Path: <stranger@example.com>
        From: stranger@example.com
        To: category@bar.com
        Subject: Line breaks inside inline elements
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <#{SecureRandom.hex}@example.com>
        MIME-Version: 1.0
        Content-Type: text/html; charset=UTF-8

        <html><body>#{html}</body></html>
      EMAIL
    end

    it "processes deeply nested inline elements without stalling the mail worker" do
      html = "<div>#{"a<br>b<br>c<br>d<span>" * 100}x#{"</span>" * 100}</div>"

      expect {
        Timeout.timeout(10) { Email::Receiver.new(raw_html_email(html)).process! }
      }.to change(Topic, :count).by(1)
    end

    it "processes a wide inline element without stalling the mail worker" do
      html = "<div><span>#{"a<br>" * 10_000}</span></div>"

      expect {
        Timeout.timeout(10) { Email::Receiver.new(raw_html_email(html)).process! }
      }.to change(Topic, :count).by(1)
    end
  end

  describe "#reply_by_email_address_regex" do
    before do
      SiteSetting.reply_by_email_address = ""
      SiteSetting.alternative_reply_by_email_addresses = ""
    end

    it "matches nothing when reply_by_email_address is blank" do
      expect(Email::Receiver.reply_by_email_address_regex).to eq(/$a/)
    end

    it "uses 'reply_by_email_address' site setting" do
      SiteSetting.reply_by_email_address = "foo+%{reply_key}@bar.com"
      expect(Email::Receiver.reply_by_email_address_regex).to eq(/foo\+?(\h{32})?@bar\.com/)
    end

    it "uses 'alternative_reply_by_email_addresses' site setting" do
      SiteSetting.alternative_reply_by_email_addresses = "alt.foo+%{reply_key}@bar.com"
      expect(Email::Receiver.reply_by_email_address_regex).to eq(/alt\.foo\+?(\h{32})?@bar\.com/)
    end

    it "combines both 'reply_by_email' settings" do
      SiteSetting.reply_by_email_address = "foo+%{reply_key}@bar.com"
      SiteSetting.alternative_reply_by_email_addresses = "alt.foo+%{reply_key}@bar.com"
      expect(Email::Receiver.reply_by_email_address_regex).to eq(
        /foo\+?(\h{32})?@bar\.com|alt\.foo\+?(\h{32})?@bar\.com/,
      )
    end
  end

  describe "#check_address" do
    context "when e-mail is associated with a reply key" do
      before { SiteSetting.reply_by_email_address = "foo+%{reply_key}@bar.com" }

      it "returns nil when the key is invalid" do
        expect(Email::Receiver.check_address("fake@fake.com")).to be_nil
        expect(
          Email::Receiver.check_address("foo+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com"),
        ).to be_nil
      end

      context "with a valid reply" do
        it "returns the destination when the key is valid" do
          post_reply_key = Fabricate(:post_reply_key, reply_key: "4f97315cc828096c9cb34c6f1a0d6fe8")

          dest = Email::Receiver.check_address("foo+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com")

          expect(dest).to eq(post_reply_key)
        end
      end
    end

    context "when address is associated with a category" do
      fab!(:category) { Fabricate(:category, email_in: "category@bar.com") }

      it "returns the destination category" do
        dest = described_class.check_address("category@bar.com")

        expect(dest).to eq(category)
      end
    end
  end

  describe "staged users" do
    before { SiteSetting.enable_staged_users = true }

    shared_examples "does not create staged users" do |email_name, expected_exception|
      it "does not create staged users" do
        staged_user_count = User.where(staged: true).count
        User.expects(:create).never
        User.expects(:create!).never

        if expected_exception
          expect { process(email_name) }.to raise_error(expected_exception)
        else
          process(email_name)
        end

        expect(User.where(staged: true).count).to eq(staged_user_count)
      end
    end

    shared_examples "cleans up staged users" do |email_name, expected_exception|
      it "cleans up staged users" do
        staged_user_count = User.where(staged: true).count
        expect { process(email_name) }.to raise_error(expected_exception)
        expect(User.where(staged: true).count).to eq(staged_user_count)
      end
    end

    context "when email address is screened" do
      before { ScreenedEmail.expects(:should_block?).with("screened@mail.com").returns(true) }

      include_examples "does not create staged users",
                       :screened_email,
                       Email::Receiver::ScreenedEmailError
    end

    context "when the mail is auto generated" do
      include_examples "does not create staged users",
                       :auto_generated_header,
                       Email::Receiver::AutoGeneratedEmailError
    end

    context "when email is a bounced email" do
      include_examples "does not create staged users",
                       :bounced_email,
                       Email::Receiver::BouncedEmailError
    end

    context "when the body is blank" do
      include_examples "does not create staged users",
                       :no_body,
                       Email::Receiver::NoBodyDetectedError
    end

    context "when unsubscribe via email is not allowed" do
      include_examples "does not create staged users",
                       :unsubscribe_new_user,
                       Email::Receiver::UnsubscribeNotAllowed
    end

    context "when From email address is not on allowlist" do
      before do
        SiteSetting.allowed_email_domains = "example.com|bar.com"
        Fabricate(:group, incoming_email: "some_group@bar.com")
      end

      include_examples "does not create staged users",
                       :blocklist_allowlist_email,
                       Email::Receiver::EmailNotAllowed
    end

    context "when From email address is on blocklist" do
      before do
        SiteSetting.blocked_email_domains = "email.com|mail.com"
        Fabricate(:group, incoming_email: "some_group@bar.com")
      end

      include_examples "does not create staged users",
                       :blocklist_allowlist_email,
                       Email::Receiver::EmailNotAllowed
    end

    context "with blocklist and allowlist for To and Cc" do
      before { Fabricate(:group, incoming_email: "some_group@bar.com") }

      it "does not create staged users for email addresses not on allowlist" do
        SiteSetting.allowed_email_domains = "mail.com|example.com"
        process(:blocklist_allowlist_email)

        expect(User.find_by_email("alice@foo.com")).to be_nil
        expect(User.find_by_email("bob@foo.com")).to be_nil
        expect(User.find_by_email("carol@example.com")).to be_present
      end

      it "does not create staged users for email addresses on blocklist" do
        SiteSetting.blocked_email_domains = "email.com|foo.com"
        process(:blocklist_allowlist_email)

        expect(User.find_by_email("alice@foo.com")).to be_nil
        expect(User.find_by_email("bob@foo.com")).to be_nil
        expect(User.find_by_email("carol@example.com")).to be_present
      end
    end

    context "when destinations aren't matching any of the incoming emails" do
      include_examples "does not create staged users",
                       :bad_destinations,
                       Email::Receiver::BadDestinationAddress
    end

    context "when email is sent to category" do
      context "when email is sent by a new user and category does not allow strangers" do
        fab!(:category) do
          Fabricate(:category, email_in: "category@foo.com", email_in_allow_strangers: false)
        end

        include_examples "does not create staged users",
                         :new_user,
                         Email::Receiver::StrangersNotAllowedError
      end

      context "when email has no date" do
        fab!(:category) do
          Fabricate(:category, email_in: "category@foo.com", email_in_allow_strangers: true)
        end

        it "includes the translated string in the error" do
          expect { process(:no_date) }.to raise_error(Email::Receiver::InvalidPost).with_message(
            I18n.t("system_messages.email_reject_invalid_post_specified.date_invalid"),
          )
        end

        include_examples "does not create staged users", :no_date, Email::Receiver::InvalidPost
      end

      context "with forwarded emails behaviour set to quote" do
        before { SiteSetting.forwarded_emails_behaviour = "quote" }

        context "with a category which allows strangers" do
          fab!(:category) do
            Fabricate(:category, email_in: "team@bar.com", email_in_allow_strangers: true)
          end
          include_examples "creates topic with forwarded message as quote",
                           :category,
                           "team@bar.com"
        end

        context "with a category which doesn't allow strangers" do
          fab!(:category) do
            Fabricate(:category, email_in: "team@bar.com", email_in_allow_strangers: false)
          end
          include_examples "cleans up staged users",
                           :forwarded_email_1,
                           Email::Receiver::StrangersNotAllowedError
        end
      end
    end

    context "when email is a reply" do
      before { configure_reply_by_email }

      let(:reply_key) { "4f97315cc828096c9cb34c6f1a0d6fe8" }
      fab!(:category)
      fab!(:user) { Fabricate(:user, email: "discourse@bar.com", refresh_auto_groups: true) }
      fab!(:user2) { Fabricate(:user, email: "someone_else@bar.com") }
      fab!(:topic) { create_topic(category: category, user: user) }
      fab!(:post) { create_post(topic: topic, user: user) }

      let!(:post_reply_key) do
        Fabricate(:post_reply_key, reply_key: reply_key, user: user, post: post)
      end

      it "uses receipt time for replies and their topic activity and close timer" do
        now = freeze_time Time.zone.now.round
        admin = Fabricate(:admin)
        topic.set_or_create_timer(
          TopicTimer.types[:close],
          nil,
          by_user: admin,
          based_on_last_post: true,
          duration_minutes: 1440,
        )
        mail = Mail.read_from_string(email(:reply_user_matching))
        mail.date = 2.days.ago

        expect { Email::Receiver.new(mail.to_s).process! }.to change { topic.posts.count }.by(1)

        reply = topic.posts.order(:post_number).last
        expect(reply.created_at).to eq_time(now)
        expect(topic.reload.last_posted_at).to eq_time(now)
        expect(topic.bumped_at).to eq_time(now)
        expect(topic.public_topic_timer.reload.execute_at).to eq_time(now + 24.hours)
      end

      it "preserves historical reply dates during imports" do
        mail = Mail.read_from_string(email(:reply_user_matching))
        mail.date = 2.days.ago

        expect { Email::Receiver.new(mail.to_s, import_mode: true).process! }.to change {
          topic.posts.count
        }.by(1)

        expect(topic.posts.order(:post_number).last.created_at).to eq_time(mail.date)
      end

      context "when the email address isn't matching the one we sent the notification to" do
        include_examples "does not create staged users",
                         :reply_user_not_matching,
                         Email::Receiver::ReplyUserNotMatchingError
      end

      context "with forwarded emails behaviour set to create replies" do
        before { SiteSetting.forwarded_emails_behaviour = "create_replies" }

        context "when a reply contains a forwarded email" do
          include_examples "does not create staged users", :reply_and_forwarded
        end

        context "with forwarded email to category that doesn't allow strangers" do
          before { category.update!(email_in: "team@bar.com", email_in_allow_strangers: false) }

          include_examples "cleans up staged users",
                           :forwarded_email_1,
                           Email::Receiver::StrangersNotAllowedError
        end
      end
    end

    context "when replying without key is allowed" do
      fab!(:group) { Fabricate(:group, incoming_email: "team@bar.com") }
      let!(:topic) do
        configure_reply_by_email
        SiteSetting.find_related_post_with_key = false
        process(:email_reply_1)
        Topic.last
      end

      context "when the topic was deleted" do
        before { topic.update_columns(deleted_at: 1.day.ago) }

        include_examples "cleans up staged users",
                         :email_reply_staged,
                         Email::Receiver::TopicNotFoundError
      end

      context "when the topic was closed" do
        before { topic.update_columns(closed: true) }

        include_examples "cleans up staged users",
                         :email_reply_staged,
                         Email::Receiver::TopicClosedError
      end

      context "when they aren't allowed to like a post" do
        before { topic.update_columns(archived: true) }

        include_examples "cleans up staged users",
                         :email_reply_like,
                         Email::Receiver::InvalidPostAction
      end
    end

    it "does not remove the incoming email record when staged users are deleted" do
      expect { process(:bad_destinations) }.to change { IncomingEmail.count }.and raise_error(
              Email::Receiver::BadDestinationAddress,
            )
      expect(IncomingEmail.last.message_id).to eq("9@foo.bar.mail")
    end
  end

  describe "mailman mirror" do
    fab!(:category, :mailinglist_mirror_category)

    it "uses 'from' email address" do
      expect { process(:mailman_1) }.to change { Topic.count }
      user = Topic.last.user
      expect(user.email).to eq("some@one.com")
      expect(user.name).to eq("Some One")
    end

    it "uses 'reply-to' email address" do
      expect { process(:mailman_2) }.to change { Topic.count }
      user = Topic.last.user
      expect(user.email).to eq("some@one.com")
      expect(user.name).to eq("Some")
    end

    it "uses 'x-mailfrom' email address and name from CC" do
      expect { process(:mailman_3) }.to change { Topic.count }
      user = Topic.last.user
      expect(user.email).to eq("some@one.com")
      expect(user.name).to eq("Some One")
    end

    it "uses 'x-original-from' email address" do
      expect { process(:mailman_4) }.to change { Topic.count }
      user = Topic.last.user
      expect(user.email).to eq("some@one.com")
      expect(user.name).to eq("Some")
    end
  end

  describe "mailing list mirror" do
    fab!(:category, :mailinglist_mirror_category)

    before { SiteSetting.block_auto_generated_emails = true }

    it "allows creating a topic from an autogenerated email" do
      expect { process(:mailinglist) }.to change { Topic.count }
      expect(IncomingEmail.last.is_auto_generated).to eq(false)
    end

    it "allows replying without a reply key" do
      process(:mailinglist)
      topic = Topic.last

      expect { process(:mailinglist_reply) }.to change { topic.posts.count }
    end

    it "does not use a mirror destination to reply to a private message" do
      private_message_author = Fabricate(:user, refresh_auto_groups: true)
      private_message_recipient = Fabricate(:user, refresh_auto_groups: true)
      attacker_recipient = Fabricate(:user, email: "attacker-recipient@example.com")
      private_message =
        Fabricate(
          :private_message_topic,
          user: private_message_author,
          recipient: private_message_recipient,
        )
      private_post = create_post(topic: private_message, user: private_message_author)
      attacker_email = <<~EMAIL
        From: attacker@example.com
        To: list@example.com
        Cc: #{attacker_recipient.email}
        Subject: Re: private message
        In-Reply-To: <discourse/post/#{private_post.id}@#{Email::MessageIdService.host}>
        References: <discourse/post/#{private_post.id}@#{Email::MessageIdService.host}>
        Message-ID: <attacker-private-message@example.com>
        Date: Wed, 11 Mar 2026 10:00:00 +0000

        Attacker-controlled private message content.
      EMAIL

      expect { Email::Receiver.new(attacker_email).process! }.not_to change {
        private_message.posts.count
      }
      expect(private_message.allowed_users).to contain_exactly(
        private_message_author,
        private_message_recipient,
      )
    end

    it "skips validations for staged users" do
      Fabricate(:user, email: "alice@foo.com", staged: true)
      expect { process(:mailinglist_short_message) }.to change { Topic.count }
    end

    it "skips validations for regular users" do
      Fabricate(:user, email: "alice@foo.com", refresh_auto_groups: true)
      expect { process(:mailinglist_short_message) }.to change { Topic.count }
    end

    context "with read-only category" do
      before do
        category.set_permissions(everyone: :readonly)
        category.save!

        Fabricate(:user, email: "alice@foo.com", refresh_auto_groups: true)
        Fabricate(:user, email: "bob@bar.com", refresh_auto_groups: true)
      end

      it "allows creating a topic in the read-only category" do
        expect { process(:mailinglist) }.to change { Topic.count }
      end

      it "allows replying in the read-only category" do
        process(:mailinglist)
        topic = Topic.last

        expect { process(:mailinglist_reply) }.to change { topic.posts.count }
      end
    end

    it "ignores unsubscribe email" do
      SiteSetting.unsubscribe_via_email = true
      Fabricate(:user, email: "alice@foo.com", refresh_auto_groups: true)

      expect { process("mailinglist_unsubscribe") }.to_not change {
        ActionMailer::Base.deliveries.count
      }
    end

    it "ignores dmarc fails" do
      expect { process("mailinglist_dmarc_fail") }.to change { Topic.count }

      post = Topic.last.first_post
      expect(post.hidden).to eq(false)
      expect(post.hidden_reason_id).to be_nil
    end

    it "allows a reply command from a substituted author on a mailing list mirror" do
      SiteSetting.email_in_authserv_id = "example.com"
      author = Fabricate(:user, email: "bob@bar.com", refresh_auto_groups: true)
      topic =
        Fabricate(:topic, category: category, user: Fabricate(:user, refresh_auto_groups: true))
      post = Fabricate(:post, topic: topic)
      Fabricate(:incoming_email, post: post, topic: topic, message_id: "mirror-target@example.com")

      mail = Mail.new(<<~EMAIL)
        From: Example List <list@ml.example.com>
        X-Original-From: Bob <bob@bar.com>
        Reply-To: Bob <bob@bar.com>
        Authentication-Results: example.com; dmarc=pass
        To: #{category.email_in}
        Subject: Re: #{topic.title}
        In-Reply-To: <mirror-target@example.com>
        References: <mirror-target@example.com>
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <mirror-command@example.com>
        Content-Type: text/plain; charset=UTF-8

        mute
      EMAIL

      expect { Email::Receiver.new(mail.to_s).process! }.not_to raise_error

      expect(TopicUser.find_by(user: author, topic: topic).notification_level).to eq(
        NotificationLevels.topic_levels[:muted],
      )
    end

    it "routes to a mailing list mirror when another destination is rejected as a private message" do
      SiteSetting.email_in_authserv_id = "example.com"
      Fabricate(:group, incoming_email: "team@bar.com")
      Fabricate(:user, email: "bob@bar.com", refresh_auto_groups: true)

      mail = Mail.new(<<~EMAIL)
        From: Example List <list@ml.example.com>
        X-Original-From: Bob <bob@bar.com>
        Reply-To: Bob <bob@bar.com>
        Authentication-Results: example.com; dmarc=pass
        To: team@bar.com, #{category.email_in}
        Subject: Cross-posted mailing list message
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <cross-posted-mirror@example.com>
        Content-Type: text/plain; charset=UTF-8

        This message is addressed to a group inbox and a mailing list mirror.
      EMAIL

      expect { Email::Receiver.new(mail.to_s).process! }.to change { Topic.count }.by(
        1,
      ).and not_change { Topic.where(archetype: Archetype.private_message).count }

      topic = Topic.last
      expect(topic.category).to eq(category)
      expect(topic.private_message?).to be(false)
    end
  end

  it "tries to fix unparsable email addresses in To and CC headers" do
    expect { process(:unparsable_email_addresses) }.to raise_error(
      Email::Receiver::BadDestinationAddress,
    )

    email = IncomingEmail.last
    expect(email.to_addresses).to eq("foo@bar.com")
    expect(email.cc_addresses).to eq("bob@example.com;carol@example.com")
  end

  describe "#select_body" do
    let(:email) { <<~EMAIL }
      MIME-Version: 1.0
      Date: Tue, 01 Jan 2019 00:00:00 +0300
      Subject: An email with whitespaces
      From: Foo <foo@discourse.org>
      To: bar@discourse.org
      Content-Type: text/plain; charset="UTF-8"

          This is a line that will be stripped
          This is another line that will be stripped

      This is a line that will not be touched.
      This is another line that will not be touched.

      * list

        * sub-list

      - list

        - sub-list

      + list

        + sub-list

      [code]
        1.upto(10).each do |i|
          puts i
        end

      ```
        # comment
      [/code]

          This is going to be stripped too.

      ```
        1.upto(10).each do |i|
          puts i
        end

      [/code]
        # comment
      ```

              This is going to be stripped too.

      Bye!
      EMAIL

    let(:stripped_text) { <<~MD }
      This is a line that will be stripped
      This is another line that will be stripped

      This is a line that will not be touched.
      This is another line that will not be touched.

      * list

        * sub-list

      - list

        - sub-list

      + list

        + sub-list

      [code]
        1.upto(10).each do |i|
          puts i
        end

      ```
        # comment
      [/code]

      This is going to be stripped too.

      ```
        1.upto(10).each do |i|
          puts i
        end

      [/code]
        # comment
      ```

      This is going to be stripped too.

      Bye!
      MD

    it "preserves text siblings and content in independent containers" do
      mail = <<~EMAIL
        Content-Type: text/html; charset=UTF-8

        <div>
          <p>Reply</p>
          <div id="Signature">Signature</div>
          Keep this text
          <p>Quoted reply</p>
        </div>
        <div><p>Independent content</p></div>
      EMAIL

      body, elided = described_class.new(mail).select_body

      expect(body).to eq("Reply\n\nKeep this text\n\nIndependent content")
      expect(elided).to eq("Signature\n\nQuoted reply")
    end

    it "preserves Outlook trimmed content order and content following horizontal rules" do
      mail = <<~EMAIL
        Content-Type: text/html; charset=UTF-8

        <p>Reply</p>
        <hr>
        <p>More reply</p>
        <div id="Signature">Signature</div>
        <div>
          <p>Quoted reply</p>
          <div id="Signature">Nested signature</div>
          <p>Nested quote</p>
        </div>
        <p>Outside quote</p>
      EMAIL

      body, elided = described_class.new(mail).select_body

      expect(body).to eq("Reply\n\nMore reply")
      expect(elided).to eq(
        "---\n\nSignature\n\nQuoted reply\n\nOutside quote\n\nNested signature\n\nNested quote",
      )
    end

    it "preserves Apple Mail signature markers while trimming following elements" do
      mail = <<~EMAIL
        Content-Type: text/html; charset=UTF-8

        <p>Reply</p>
        <div id="AppleMailSignature">Signature</div>
        <p>Quoted reply</p>
      EMAIL

      body, elided = described_class.new(mail).select_body

      expect(body).to eq("Reply\n\nSignature")
      expect(elided).to eq("Quoted reply")
    end

    it "strips lines if strip_incoming_email_lines is enabled" do
      SiteSetting.strip_incoming_email_lines = true

      receiver = Email::Receiver.new(email)
      text, _elided, _format = receiver.select_body
      expect(text).to eq(stripped_text)
    end

    it "works with empty mail body" do
      SiteSetting.strip_incoming_email_lines = true

      email = <<~EMAIL
        Date: Tue, 01 Jan 2019 00:00:00 +0300
        Subject: An email with whitespaces
        From: Foo <foo@discourse.org>
        To: bar@discourse.org
        Content-Type: text/plain; charset="UTF-8"

        --
        my signature

      EMAIL

      receiver = Email::Receiver.new(email)
      text, _elided, _format = receiver.select_body
      expect(text).to be_blank
    end

    it "strip unsubscribe links" do
      keep_relative = "/email/unsubscribe/#{SecureRandom.hex(32)}"
      keep_other_instance = "http://other.discourse.org/email/unsubscribe/#{SecureRandom.hex(32)}"
      strip_in_text = "#{Discourse.base_url}/email/unsubscribe/#{SecureRandom.hex(32)}"
      strip_in_elided = "#{Discourse.base_url}/email/unsubscribe/#{SecureRandom.hex(32)}"

      email = <<~EMAIL
        Date: Fri, 10 Jan 2024 13:25:42 +0100
        Subject: Will this be stripped?
        From: Foo <foo@discourse.org>
        To: bar@discourse.org
        Content-Type: text/plain; charset="UTF-8"

        This is a line that will not be touched.

        This is a [relative](#{keep_relative}) link.

        This one is from <a href="#{keep_other_instance}">another instance</a>

        Here's my unsubscribe link: #{strip_in_text}

        XoXo

        ---

        To unsubscribe from these emails, [click here](#{strip_in_elided}).
      EMAIL

      text, elided, _ = Email::Receiver.new(email).select_body

      expect(text).to_not include(strip_in_text)
      expect(text).to include(keep_relative, keep_other_instance)
      expect(elided).to_not include(strip_in_elided)
    end
  end

  describe "replying to digest" do
    fab!(:user)
    fab!(:digest_message_id) { "7402d8ae-1c6e-44bc-9948-48e007839bcc@localhost" }
    fab!(:email_log) do
      Fabricate(
        :email_log,
        user: user,
        email_type: "digest",
        to_address: user.email,
        message_id: digest_message_id,
      )
    end
    let(:email) { <<~EMAIL }
      MIME-Version: 1.0
      Date: Tue, 01 Jan 2019 00:00:00 +0300
      From: someone <#{user.email}>
      To: Discourse <#{SiteSetting.notification_email}>
      Message-ID: <CANtGPwC3ZmWSxnnEuJHfosbtc9d0-ZV02b_7KuyircDt4peDC2@mail.gmail.com>
      In-Reply-To: <#{digest_message_id}>
      Subject: Re: [Discourse] Summary
      References: <#{digest_message_id}>
      Content-Type: text/plain; charset="UTF-8"

      hello there! I like the digest!

      EMAIL

    before { Jobs.run_immediately! }

    it "returns a ReplyToDigestError" do
      expect { Email::Receiver.new(email).process! }.to raise_error(
        Email::Receiver::ReplyToDigestError,
      )
    end
  end

  describe "find_related_post" do
    let(:user) { Fabricate(:user) }
    let(:group) { Fabricate(:group, users: [user]) }

    let(:email_1) { <<~EMAIL }
      MIME-Version: 1.0
      Date: Wed, 01 Jan 2019 12:00:00 +0200
      Message-ID: <7aN1uwcokt2xkfG3iYrpKmiuVhy4w9b5@mail.gmail.com>
      Subject: Lorem ipsum dolor sit amet
      From: Dan Ungureanu <dan@discourse.org>
      To: team-test@discourse.org
      Content-Type: text/plain; charset="UTF-8"

      Lorem ipsum dolor sit amet, consectetur adipiscing elit. Maecenas
      semper, erat tempor sodales commodo, mi diam tempus lorem, in vehicula
      leo libero quis lacus. Nullam justo nunc, sagittis nec metus placerat,
      auctor condimentum neque. Sed risus purus, fermentum eget purus
      porttitor, finibus efficitur orci. Integer tempus mi nec odio
      elementum pulvinar. Pellentesque sed fringilla nulla, ac mollis quam.
      Vivamus semper lacinia scelerisque. Cras urna magna, porttitor nec
      libero quis, congue viverra sapien. Nulla sodales ac tellus a
      suscipit.
      EMAIL

    let(:post_2) do
      incoming_email =
        IncomingEmail.find_by(message_id: "7aN1uwcokt2xkfG3iYrpKmiuVhy4w9b5@mail.gmail.com")

      PostCreator.create(
        user,
        raw:
          "Vestibulum rutrum tortor vitae arcu varius, non vestibulum ipsum tempor. Integer nibh libero, dignissim eu velit vel, interdum posuere mi. Aliquam erat volutpat. Pellentesque id nulla ultricies, eleifend ipsum non, fringilla purus. Aliquam pretium dolor lobortis urna volutpat, vel consectetur arcu porta. In non erat quis nibh gravida pharetra consequat vel risus. Aliquam rutrum consectetur est ac posuere. Praesent mattis nunc risus, a molestie lectus accumsan porta.",
        topic_id: incoming_email.topic_id,
      )
    end

    let(:email_3) { <<~EMAIL }
      MIME-Version: 1.0
      Date: Wed, 01 Jan 2019 12:00:00 +0200
      References: <7aN1uwcokt2xkfG3iYrpKmiuVhy4w9b5@mail.gmail.com> <topic/#{post_2.topic_id}/#{post_2.id}@test.localhost>
      In-Reply-To: <topic/#{post_2.topic_id}/#{post_2.id}@test.localhost>
      Message-ID: <w1vdxT8ebJjZQQp7XyDdEJaSscE9qRjr@mail.gmail.com>
      Subject: Re: Lorem ipsum dolor sit amet
      From: Dan Ungureanu <dan@discourse.org>
      To: team-test@discourse.org
      Content-Type: text/plain; charset="UTF-8"

      Integer mattis suscipit facilisis. Ut ullamcorper libero at faucibus
      sodales. Ut suscipit elit ac dui porta consequat. Suspendisse potenti.
      Nam ut accumsan dui, eget commodo sapien. Etiam ultrices elementum
      cursus. Vivamus et diam et orci lobortis porttitor. Aliquam
      scelerisque ex a imperdiet ornare. Donec interdum laoreet posuere.
      Nulla sagittis, velit id posuere sollicitudin, elit nunc laoreet
      libero, vitae aliquet tortor eros at est. Donec vitae massa vehicula,
      aliquet libero non, porttitor ipsum. Phasellus pellentesque sodales
      lacus eu sagittis. Aliquam ut condimentum nisi. Nulla in placerat
      felis. Sed pellentesque, massa auctor venenatis gravida, risus lorem
      iaculis mi, at hendrerit nisi turpis sit amet metus. Nulla egestas
      ante eget nisi luctus consectetur.
      EMAIL

    def receive(email_string)
      Email::Receiver.new(email_string, destinations: [group]).process!
    end

    it "makes all posts in same topic" do
      expect { receive(email_1) }.to change { Topic.count }.by(1).and change {
              Post.where(post_type: Post.types[:regular]).count
            }.by(1)
      expect { post_2 }.to not_change { Topic.count }.and change {
              Post.where(post_type: Post.types[:regular]).count
            }.by(1)
      expect { receive(email_3) }.to not_change { Topic.count }.and change {
              Post.where(post_type: Post.types[:regular]).count
            }.by(1)
    end
  end

  it "fixes valid addresses in embedded emails" do
    Fabricate(:group, incoming_email: "group-fwd@example.com")
    process(:long_embedded_email_headers)
    incoming_email = IncomingEmail.find_by(message_id: "example1@mail.gmail.com")
    expect(incoming_email.cc_addresses).to include("a@example.com")
    expect(incoming_email.cc_addresses).to include("c@example.com")
  end

  context "with reply_by_email configured" do
    before { configure_reply_by_email }

    it "raises an OldDestinationError when notification is too old" do
      SiteSetting.disallow_reply_by_email_after_days = 2

      topic = Fabricate(:topic)
      post = Fabricate(:post, topic: topic)
      Fabricate(:user, email: "discourse@bar.com")

      mail = email(:old_destination).gsub(":post_id", post.id.to_s)
      expect { Email::Receiver.new(mail).process! }.to raise_error(
        Email::Receiver::BadDestinationAddress,
      )

      IncomingEmail.destroy_all
      post.update!(created_at: 3.days.ago)

      expect { Email::Receiver.new(mail).process! }.to raise_error(
        Email::Receiver::OldDestinationError,
      )
      expect(IncomingEmail.last.error).to eq("Email::Receiver::OldDestinationError")

      SiteSetting.disallow_reply_by_email_after_days = 0
      IncomingEmail.destroy_all

      expect { Email::Receiver.new(mail).process! }.to raise_error(
        Email::Receiver::BadDestinationAddress,
      )
    end

    it "doesn't raise an InactiveUserError when the sender is staged" do
      user = Fabricate(:user, email: "staged@bar.com", active: false, staged: true)
      post = Fabricate(:post)

      Fabricate(
        :post_reply_key,
        user: user,
        post: post,
        reply_key: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      )

      expect { process(:staged_sender) }.not_to raise_error
    end

    it "raises a FromReplyByAddressError when the email is from the reply by email address" do
      expect { process(:from_reply_by_email_address) }.to raise_error(
        Email::Receiver::FromReplyByAddressError,
      )
    end

    # bounce handling depends on reply_by_email being enabled
    describe "bounces" do
      it "raises a BouncerEmailError" do
        expect { process(:bounced_email) }.to raise_error(Email::Receiver::BouncedEmailError)
        expect(IncomingEmail.last.is_bounce).to eq(true)

        expect { process(:bounced_email_multiple_status_codes) }.to raise_error(
          Email::Receiver::BouncedEmailError,
        )
        expect(IncomingEmail.last.is_bounce).to eq(true)
      end

      describe "creating whisper post in PMs for staged users" do
        let(:email_address) { "linux-admin@b-s-c.co.jp" }
        fab!(:user1) { Fabricate(:user, refresh_auto_groups: true) }
        let(:user2) { Fabricate(:staged, email: email_address) }
        let(:topic) do
          Fabricate(
            :topic,
            archetype: "private_message",
            category_id: nil,
            user: user1,
            allowed_users: [user1, user2],
          )
        end
        let(:post) { create_post(topic: topic, user: user1) }

        before do
          SiteSetting.enable_staged_users = true
          SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
        end

        it "when bounce without verp" do
          Fabricate(
            :post_reply_key,
            reply_key: "4f97315cc828096c9cb34c6f1a0d6fe8",
            user: user2,
            post: post,
          )

          expect { process(:bounced_email) }.to raise_error(Email::Receiver::BouncedEmailError)
          post = Post.last
          expect(post.whisper?).to eq(true)
          expect(post.raw).to eq(
            I18n.t(
              "system_messages.email_bounced",
              email: email_address,
              raw: "Your email bounced",
            ).strip,
          )
          expect(IncomingEmail.last.is_bounce).to eq(true)
        end

        context "when bounce with verp" do
          let(:bounce_key) { "14b08c855160d67f2e0c2f8ef36e251e" }
          let!(:bounce_post_reply_key) do
            Fabricate(:post_reply_key, reply_key: bounce_key, user: user2, post: post)
          end
          let!(:bounce_email_log) do
            Fabricate(
              :email_log,
              to_address: email_address,
              user: user2,
              bounce_key: bounce_key,
              post: post,
            )
          end

          before { SiteSetting.reply_by_email_address = "foo+%{reply_key}@discourse.org" }

          it "creates a post with the bounce error" do
            expect { process(:hard_bounce_via_verp) }.to raise_error(
              Email::Receiver::BouncedEmailError,
            )
            post = Post.last
            expect(post.whisper?).to eq(true)
            expect(post.raw).to eq(
              I18n.t(
                "system_messages.email_bounced",
                email: email_address,
                raw: "Your email bounced",
              ).strip,
            )
            expect(IncomingEmail.last.is_bounce).to eq(true)
          end

          it "updates the email log with the bounce error message" do
            expect { process(:hard_bounce_via_verp) }.to raise_error(
              Email::Receiver::BouncedEmailError,
            )
            email_log = EmailLog.find_by(bounce_key: bounce_key)
            expect(email_log.bounced).to eq(true)
            expect(email_log.bounce_error_code).to eq("5.1.1")
          end
        end
      end
    end

    describe "reply" do
      let(:reply_key) { "4f97315cc828096c9cb34c6f1a0d6fe8" }
      fab!(:category)
      fab!(:user) { Fabricate(:user, email: "discourse@bar.com", refresh_auto_groups: true) }
      fab!(:topic) { create_topic(category: category, user: user) }
      fab!(:post) { create_post(topic: topic) }

      let!(:post_reply_key) do
        Fabricate(:post_reply_key, reply_key: reply_key, user: user, post: post)
      end

      let :topic_user do
        TopicUser.find_by(topic_id: topic.id, user_id: user.id)
      end

      it "accepts reply from secondary email address" do
        Fabricate(:secondary_email, email: "someone_else@bar.com", user: user)

        expect { process(:reply_user_not_matching) }.to change { topic.posts.count }

        post = Post.last

        expect(post.raw).to eq("Lorem ipsum dolor sit amet, consectetur adipiscing elit.")

        expect(post.user).to eq(user)
      end

      it "uses MD5 of 'mail_string' there is no message_id" do
        mail_string = email(:missing_message_id)
        expect { Email::Receiver.new(mail_string).process! }.to change { IncomingEmail.count }
        expect(IncomingEmail.last.message_id).to eq(Digest::MD5.hexdigest(mail_string))
      end

      it "raises a ReplyUserNotMatchingError when the email address isn't matching the one we sent the notification to" do
        Fabricate(:user, email: "someone_else@bar.com")
        expect { process(:reply_user_not_matching) }.to raise_error(
          Email::Receiver::ReplyUserNotMatchingError,
        )
      end

      it "raises a ReplyNotAllowedError when user without permissions is replying" do
        Fabricate(:user, email: "bob@bar.com")
        category.set_permissions(admins: :full)
        category.save
        expect { process(:reply_user_not_matching_but_known) }.to raise_error(
          Email::Receiver::ReplyNotAllowedError,
        )
      end

      it "creates the reply" do
        expect { process(:reply_user_matching) }.to change { topic.posts.count }
      end

      it "works when sent to an alternative reply address" do
        SiteSetting.alternative_reply_by_email_addresses = "alt+%{reply_key}@bar.com"
        expect { process(:reply_user_matching_alternativereplyaddr) }.to change {
          topic.posts.count
        }
      end

      it "raises a TopicNotFoundError when the topic was deleted" do
        topic.update_columns(deleted_at: 1.day.ago)
        expect { process(:reply_user_matching) }.to raise_error(Email::Receiver::TopicNotFoundError)
      end

      context "with a closed topic" do
        before { topic.update_columns(closed: true) }

        it "raises a TopicClosedError when the topic was closed" do
          expect { process(:reply_user_matching) }.to raise_error(Email::Receiver::TopicClosedError)
        end

        it "Can watch topics via the watch command" do
          # TODO support other locales as well, the tricky thing is that these string live in
          # client.yml not on server yml so it is a bit tricky to find

          topic.update_columns(closed: true)
          process(:watch)
          expect(topic_user.notification_level).to eq(NotificationLevels.topic_levels[:watching])
        end

        it "Can mute topics via the mute command" do
          process(:mute)
          expect(topic_user.notification_level).to eq(NotificationLevels.topic_levels[:muted])
        end

        it "can track a topic via the track command" do
          process(:track)
          expect(topic_user.notification_level).to eq(NotificationLevels.topic_levels[:tracking])
        end
      end

      it "raises an InvalidPost when there was an error while creating the post" do
        expect { process(:too_small) }.to raise_error(Email::Receiver::TooShortPost)
      end

      it "raises an InvalidPost when there are too may mentions" do
        SiteSetting.max_mentions_per_post = 1
        Fabricate(:user, username: "user1")
        Fabricate(:user, username: "user2")
        expect { process(:too_many_mentions) }.to raise_error(Email::Receiver::InvalidPost)
      end

      it "raises an InvalidPostAction when they aren't allowed to like a post" do
        topic.update_columns(archived: true)
        expect { process(:like) }.to raise_error(Email::Receiver::InvalidPostAction)
      end

      it "creates a new reply post" do
        handler_calls = 0
        handler = proc { |_| handler_calls += 1 }

        DiscourseEvent.on(:topic_created, &handler)

        expect { process(:text_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This is a text reply :)\n\nEmail parsing should not break because of a UTF-8 character: ’",
        )
        expect(topic.posts.last.via_email).to eq(true)
        expect(topic.posts.last.cooked).not_to match(/<br/)

        expect { process(:html_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is a **HTML** reply ;)")

        DiscourseEvent.off(:topic_created, &handler)
        expect(handler_calls).to eq(0)
      end

      it "stores the created_via source against the incoming email" do
        process(:text_reply, source: :handle_mail)
        expect(IncomingEmail.last.created_via).to eq(IncomingEmail.created_via_types[:handle_mail])
        process(:text_and_html_reply, source: :pop3_poll)
        expect(IncomingEmail.last.created_via).to eq(IncomingEmail.created_via_types[:pop3_poll])
      end

      it "stores the message_id of the incoming email against the post as outbound_message_id" do
        expect { process(:text_reply, source: :handle_mail) }.to change(Post, :count)
        message_id = IncomingEmail.last.message_id
        expect(Post.last.outbound_message_id).to eq(message_id)
      end

      it "automatically elides gmail quotes" do
        SiteSetting.always_show_trimmed_content = true
        expect { process(:gmail_html_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq <<~MD.strip
        This is a **GMAIL** reply ;)

        <details class='elided'>
        <summary title='Show trimmed content'>&#183;&#183;&#183;</summary>

        This is the *elided* part!

        </details>
      MD
      end

      it "correctly extracts body from exchange emails" do
        SiteSetting.always_show_trimmed_content = true
        expect { process(:exchange_html_body) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is the **body** of the email.")
      end

      it "correctly extracts reply from exchange emails" do
        SiteSetting.always_show_trimmed_content = true
        expect { process(:exchange_html_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is the **body !!** of the email.")
      end

      it "correctly extracts body & reply from exchange emails" do
        SiteSetting.always_show_trimmed_content = true
        expect { process(:exchange_html_body_and_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq <<~MD.strip
        This is the **body** of the email.

        <details class='elided'>
        <summary title='Show trimmed content'>&#183;&#183;&#183;</summary>

        This is the *reply*!

        </details>
      MD
      end

      it "indents nested lists by a single step per level" do
        expect { process(:html_reply_with_nested_list) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("- Fruits\n  - Apples\n    - Granny Smith")
      end

      it "keeps the lists and only elides the signature from word emails" do
        expect { process(:word_html_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq <<~MD.strip
        This is the **body** of the email.

        - a bullet
        - another bullet

        And these are the steps to follow:

        1. a first step
        1. a second step

        That's all folks!
      MD
      end

      it "doesn't process email with same message-id more than once" do
        expect do
          process(:text_reply)
          process(:text_reply)
        end.to change { topic.posts.count }.by(1)
      end

      it "handles different encodings correctly" do
        expect { process(:hebrew_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("שלום! מה שלומך היום?")

        expect { process(:chinese_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("您好！ 你今天好吗？")

        expect { process(:reply_with_weird_encoding) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is a reply with a weird encoding.")

        expect { process(:reply_with_8bit_encoding) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("hab vergessen kritische zeichen einzufügen:\näöüÄÖÜß")
      end

      it "prefers text over html when site setting is disabled" do
        SiteSetting.incoming_email_prefer_html = false
        expect { process(:text_and_html_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is the *text* part.")
      end

      it "prefers html over text when site setting is enabled" do
        SiteSetting.incoming_email_prefer_html = true
        expect { process(:text_and_html_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is the **html** part.")
      end

      it "uses text when prefer_html site setting is enabled but no html is available" do
        SiteSetting.incoming_email_prefer_html = true
        expect { process(:text_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This is a text reply :)\n\nEmail parsing should not break because of a UTF-8 character: ’",
        )
      end

      it "removes the 'on <date>, <contact> wrote' quoting line" do
        expect { process(:on_date_contact_wrote) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is the actual reply.")
      end

      it "removes the 'Previous Replies' marker" do
        expect { process(:previous_replies) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This will not include the previous discussion that is present in this email.",
        )
      end

      it "removes the translated 'Previous Replies' marker from previous-replies email" do
        expect { process(:previous_replies_de) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This will not include the previous discussion that is present in this email.",
        )
      end

      it "removes the 'type reply above' marker" do
        expect { process(:reply_above) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This will not include the previous discussion that is present in this email.",
        )
      end

      it "removes the translated 'Previous Replies' marker from reply-above email" do
        expect { process(:reply_above_de) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This will not include the previous discussion that is present in this email.",
        )
      end

      it "handles multiple paragraphs" do
        expect { process(:paragraphs) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "Do you like liquorice?\n\nI really like them. One could even say that I am *addicted* to liquorice. And if\nyou can mix it up with some anise, then I'm in heaven ;)",
        )
      end

      it "raises a NoSenderDetectedError when the From header can't be parsed" do
        expect { process(:invalid_from_1) }.to raise_error(Email::Receiver::NoSenderDetectedError)
      end

      it "raises a NoSenderDetectedError when the From header doesn't contain an email address" do
        expect { process(:invalid_from_2) }.to raise_error(Email::Receiver::NoSenderDetectedError)
      end

      it "doesn't raise an AutoGeneratedEmailError due to an X-Auto-Response-Suppress header" do
        expect { process(:quirks_exchange_xars) }.to change { topic.posts.count }
      end

      it "doesn't raise an AutoGeneratedEmailError when the mail is auto generated but is allowlisted" do
        SiteSetting.auto_generated_allowlist = "foo@bar.com|discourse@bar.com"
        expect { process(:auto_generated_allowlisted) }.to change { topic.posts.count }
      end

      it "doesn't raise an AutoGeneratedEmailError when block_auto_generated_emails is disabled" do
        SiteSetting.block_auto_generated_emails = false
        expect { process(:auto_generated_unblocked) }.to change { topic.posts.count }
      end

      it "allows staged users to reply to a restricted category" do
        user.update_columns(staged: true)

        category.email_in = "category@bar.com"
        category.email_in_allow_strangers = true
        category.set_permissions(Group[:trust_level_4] => :full)
        category.save!

        expect { process(:staged_reply_restricted) }.to change { topic.posts.count }
      end

      it "posts a reply to the topic when the post was deleted" do
        post.update_columns(deleted_at: 1.day.ago)
        expect { process(:reply_user_matching) }.to change { topic.posts.count }
        expect(topic.ordered_posts.last.reply_to_post_number).to be_nil
      end

      describe "Unsubscribing via email" do
        let(:last_email) { ActionMailer::Base.deliveries.last }

        describe "unsubscribe_subject.eml" do
          it "sends an email asking the user to confirm the unsubscription" do
            expect { process("unsubscribe_subject") }.to change {
              ActionMailer::Base.deliveries.count
            }.by(1)
            expect(last_email.to.length).to eq 1
            expect(last_email.from.length).to eq 1
            expect(last_email.from).to include "noreply@#{Discourse.current_hostname}"
            expect(last_email.to).to include "discourse@bar.com"
            expect(last_email.subject).to eq I18n.t(:"unsubscribe_mailer.subject_template").gsub(
                 "%{site_title}",
                 SiteSetting.title,
               )
          end

          it "does nothing unless unsubscribe_via_email is turned on" do
            SiteSetting.unsubscribe_via_email = false
            before_deliveries = ActionMailer::Base.deliveries.count
            expect { process("unsubscribe_subject") }.to raise_error {
              Email::Receiver::BadDestinationAddress
            }
            expect(before_deliveries).to eq ActionMailer::Base.deliveries.count
          end
        end

        describe "unsubscribe_body.eml" do
          it "sends an email asking the user to confirm the unsubscription" do
            expect { process("unsubscribe_body") }.to change {
              ActionMailer::Base.deliveries.count
            }.by(1)
            expect(last_email.to.length).to eq 1
            expect(last_email.from.length).to eq 1
            expect(last_email.from).to include "noreply@#{Discourse.current_hostname}"
            expect(last_email.to).to include "discourse@bar.com"
            expect(last_email.subject).to eq I18n.t(:"unsubscribe_mailer.subject_template").gsub(
                 "%{site_title}",
                 SiteSetting.title,
               )
          end

          it "does nothing unless unsubscribe_via_email is turned on" do
            SiteSetting.unsubscribe_via_email = false
            before_deliveries = ActionMailer::Base.deliveries.count
            expect { process("unsubscribe_body") }.to raise_error { Email::Receiver::InvalidPost }
            expect(before_deliveries).to eq ActionMailer::Base.deliveries.count
          end
        end

        it "raises an UnsubscribeNotAllowed and does not send an unsubscribe email" do
          before_deliveries = ActionMailer::Base.deliveries.count
          expect { process(:unsubscribe_new_user) }.to raise_error {
            Email::Receiver::UnsubscribeNotAllowed
          }
          expect(before_deliveries).to eq ActionMailer::Base.deliveries.count
        end
      end

      it "handles inline reply" do
        expect { process(:inline_reply) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("And this is *my* reply :+1:")
      end

      it "retrieves the first part of multiple replies" do
        expect { process(:inline_mixed_replies) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "> WAT <https://bar.com/users/wat> November 28\n>\n> This is the previous post.\n\nAnd this is *my* reply :+1:\n\n> This is another post.\n\nAnd this is **another** reply.",
        )
      end

      it "strips mobile/webmail signatures" do
        expect { process(:iphone_signature) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is not the signature you're looking for.")
      end

      it "strips 'original message' context" do
        expect { process(:original_message) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is a reply :)")
      end

      it "add the 'elided' part of the original message only for private messages" do
        topic.update_columns(category_id: nil, archetype: Archetype.private_message)
        topic.allowed_users << user
        topic.save

        expect { process(:original_message) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This is a reply :)\n\n<details class='elided'>\n<summary title='Show trimmed content'>&#183;&#183;&#183;</summary>\n\n---Original Message---\nThis part should not be included\n\n</details>",
        )
      end

      it "doesn't include the 'elided' part of the original message when always_show_trimmed_content is disabled" do
        SiteSetting.always_show_trimmed_content = false
        expect { process(:original_message) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq("This is a reply :)")
      end

      it "adds the 'elided' part of the original message for public replies when always_show_trimmed_content is enabled" do
        SiteSetting.always_show_trimmed_content = true
        expect { process(:original_message) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This is a reply :)\n\n<details class='elided'>\n<summary title='Show trimmed content'>&#183;&#183;&#183;</summary>\n\n---Original Message---\nThis part should not be included\n\n</details>",
        )
      end

      it "doesn't trim the message when trim_incoming_emails is disabled" do
        SiteSetting.trim_incoming_emails = false
        expect { process(:original_message) }.to change { topic.posts.count }
        expect(topic.posts.last.raw).to eq(
          "This is a reply :)\n\n---Original Message---\nThis part should not be included",
        )
      end

      it "supports attached images in TEXT part" do
        SiteSetting.incoming_email_prefer_html = false

        expect { process(:no_body_with_image) }.to change { topic.posts.count }

        post = topic.posts.last
        upload = post.uploads.first

        expect(post.raw).to include UploadMarkdown.new(upload).to_markdown

        expect { process(:inline_image) }.to change { topic.posts.count }

        post = topic.posts.last
        upload = post.uploads.first

        expect(post.raw).to include UploadMarkdown.new(upload).to_markdown
      end

      it "supports attached images in HTML part" do
        SiteSetting.incoming_email_prefer_html = true

        expect { process(:inline_image) }.to change { topic.posts.count }

        post = topic.posts.last
        upload = post.uploads.last

        expect(post.raw).to eq(<<~MD.chomp)
      **Before**

      <img src="#{upload.short_url}" alt="内嵌图片 1">

      *After*
      MD
      end

      it "preserves backslash replacement sequences literally in inline HTML images" do
        SiteSetting.incoming_email_prefer_html = true
        raw_email = email(:inline_image).sub('alt="内嵌图片 1"') { 'alt="img\\\'"' }

        expect { Email::Receiver.new(raw_email).process! }.to change { topic.posts.count }

        post = topic.posts.last
        upload = post.uploads.last

        expect(post.raw).to eq(<<~MD.chomp)
      **Before**

      <img src="#{upload.short_url}" alt="img\\'">

      *After*
      MD
      end

      it "gracefully handles malformed images in HTML part" do
        expect { process(:inline_image_2) }.to change { topic.posts.count }

        post = topic.posts.last
        upload = post.uploads.last

        expect(post.raw).to eq(<<~MD.chomp)
      [image:#{"0" * 5000}

      [details="#{I18n.t("emails.incoming.attachments")}"]

      #{UploadMarkdown.new(upload).to_markdown}

      [/details]
      MD
      end

      it "supports attached images in signature" do
        SiteSetting.incoming_email_prefer_html = true
        SiteSetting.always_show_trimmed_content = true

        expect { process(:body_with_image) }.to change { topic.posts.count }

        post = topic.posts.last
        upload = post.uploads.last

        expect(post.raw).to eq(<<~MD.chomp)
      This is a **GMAIL** reply ;)

      <details class='elided'>
      <summary title='Show trimmed content'>&#183;&#183;&#183;</summary>

      <img src="#{upload.short_url}" width="300" height="200">

      </details>
      MD
      end

      it "supports attachments" do
        SiteSetting.authorized_extensions = "txt|jpg"
        expect { process(:attached_txt_file) }.to change { topic.posts.count }
        post = topic.posts.last
        upload = post.uploads.first

        expect(post.raw).to eq(<<~MD.chomp)
      Please find some text file attached.

      [details="#{I18n.t("emails.incoming.attachments")}"]

      #{UploadMarkdown.new(upload).to_markdown}

      [/details]
      MD

        expect { process(:apple_mail_attachment) }.to change { topic.posts.count }
        post = topic.posts.last
        upload = post.uploads.first

        expect(post.raw).to eq(<<~MD.chomp)
      Picture below.

      <img apple-inline="yes" id="06C04C58-783E-4753-9B6B-D57403903060" src="#{upload.short_url}" class="">

      Picture above.
      MD
      end

      it "tries not to repeat duplicate attachments" do
        SiteSetting.authorized_extensions = "jpg"
        SiteSetting.always_show_trimmed_content = true

        expect { process(:logo_1) }.to change { Upload.count }.by(1)
        logo = Upload.last
        expect(topic.posts.last.raw).to include logo.short_url

        expect { process(:logo_2) }.not_to change { Upload.count }
        expect(topic.posts.last.raw).to include logo.short_url
      end

      it "works with removed attachments" do
        SiteSetting.authorized_extensions = "jpg"

        expect { process(:removed_attachments) }.to change { topic.posts.count }
        expect(topic.posts.last.uploads).to be_empty
      end

      it "supports eml attachments" do
        SiteSetting.authorized_extensions = "eml"
        expect { process(:attached_eml_file) }.to change { topic.posts.count }
        post = topic.posts.last
        upload = post.uploads.first

        expect(post.raw).to eq(<<~MD.chomp)
      Please find the eml file attached.

      [details="#{I18n.t("emails.incoming.attachments")}"]

      #{UploadMarkdown.new(upload).to_markdown}

      [/details]
      MD
      end

      it "can decode attachments" do
        SiteSetting.authorized_extensions = "pdf"
        Fabricate(:group, incoming_email: "one@foo.com")

        process(:encoded_filename)
        expect(Upload.last.original_filename).to eq("This is a test.pdf")
      end

      context "when attachment is rejected" do
        it "sends out the warning email" do
          expect { process(:attached_txt_file) }.to change { EmailLog.count }.by(1)
          expect(EmailLog.last.email_type).to eq("email_reject_attachment")
          expect(topic.posts.last.uploads.size).to eq 0
        end

        it "doesn't send out the warning email if sender is staged user" do
          user.update_columns(staged: true)
          expect { process(:attached_txt_file) }.not_to change { EmailLog.count }
          expect(topic.posts.last.uploads.size).to eq 0
        end

        it "creates the post with attachment missing message" do
          missing_attachment_regex =
            Regexp.escape(I18n.t("emails.incoming.missing_attachment", filename: "text.txt"))
          expect { process(:attached_txt_file) }.to change { topic.posts.count }
          post = topic.posts.last
          expect(post.raw).to match(/#{missing_attachment_regex}/)
          expect(post.uploads.size).to eq 0
        end
      end

      it "supports emails with just an attachment" do
        SiteSetting.authorized_extensions = "pdf"
        expect { process(:attached_pdf_file) }.to change { topic.posts.count }
        post = topic.posts.last
        upload = post.uploads.last

        expect(post.raw).to include UploadMarkdown.new(upload).to_markdown
      end

      it "supports liking via email" do
        expect { process(:like) }.to change(PostAction, :count)
      end

      it "ensures posts aren't dated in the future" do
        # PostCreator doesn't provide sub-second accuracy for created_at
        now = freeze_time Time.zone.now.round

        expect { process(:from_the_future) }.to change { topic.posts.count }
        expect(topic.posts.last.created_at).to eq_time(now)
      end

      it "accepts emails with wrong reply key if the system knows about the forwarded email" do
        Fabricate(:user, email: "bob@bar.com", refresh_auto_groups: true)
        Fabricate(
          :incoming_email,
          raw: <<~RAW,
                  Return-Path: <discourse@bar.com>
                  From: Alice <discourse@bar.com>
                  To: dave@bar.com, reply+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com
                  CC: carol@bar.com, bob@bar.com
                  Subject: Hello world
                  Date: Fri, 15 Jan 2016 00:12:43 +0100
                  Message-ID: <10@foo.bar.mail>
                  Mime-Version: 1.0
                  Content-Type: text/plain; charset=UTF-8
                  Content-Transfer-Encoding: quoted-printable

                  This post was created by email.
                RAW
          from_address: "discourse@bar.com",
          to_addresses: "dave@bar.com;reply+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com",
          cc_addresses: "carol@bar.com;bob@bar.com",
          topic: topic,
          post: post,
          user: user,
        )

        expect { process(:reply_user_not_matching_but_known) }.to change { topic.posts.count }
      end

      context "when other headers name a user copied on an earlier email" do
        fab!(:copied_user) { Fabricate(:user, email: "bob@bar.com", refresh_auto_groups: true) }

        let(:mail) do
          mail = Mail.new(email(:reply_user_matching))
          mail.reply_to = copied_user.email
          mail[:x_original_from] = copied_user.email
          mail
        end

        before do
          Fabricate(
            :incoming_email,
            to_addresses: "reply+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com",
            cc_addresses: copied_user.email,
            topic: topic,
            post: post,
            user: user,
          )
        end

        it "posts the reply as the sender in the From header" do
          Email::Receiver.new(mail.to_s).process!

          expect(topic.posts.last.user).to eq(user)
        end

        it "posts as the sender in the From header when also sent to a category" do
          SiteSetting.email_in = true
          SiteSetting.email_in_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
          category.update!(email_in: "category@bar.com")
          mail.to = ["category@bar.com", *mail.to]

          Email::Receiver.new(mail.to_s).process!

          expect(Post.last.user).to eq(user)
        end
      end

      it "ignores the embedded sender when a group mailbox forwards an email to a reply key" do
        Fabricate(:group, incoming_email: "team@bar.com")

        forwarded_email = <<~EMAIL
          From: team@bar.com
          To: reply+#{reply_key}@bar.com
          Subject: Fwd: Login problems
          Date: Fri, 15 Jan 2016 00:12:43 +0100
          Message-ID: <forwarded-reply-key@bar.com>
          Content-Type: text/plain; charset=UTF-8

          Reply body.

          ---------- Forwarded message ---------
          From: #{user.email}
          Date: Thu, 14 Jan 2016 00:12:43 +0100
          Subject: Login problems
          To: team@bar.com

          Original message body.
        EMAIL

        expect { Email::Receiver.new(forwarded_email).process! }.to raise_error(
          Email::Receiver::BadDestinationAddress,
        ).and not_change { topic.posts.count }

        expect(IncomingEmail.last.from_address).to eq("team@bar.com")
      end

      it "re-enables user's PM email notifications when user replies to a private topic" do
        topic.update_columns(category_id: nil, archetype: Archetype.private_message)
        topic.allowed_users << user
        topic.save

        user.user_option.update_columns(email_messages_level: UserOption.email_level_types[:never])
        expect { process(:reply_user_matching) }.to change { topic.posts.count }
        user.reload
        expect(user.user_option.email_messages_level).to eq(UserOption.email_level_types[:always])
      end
    end
  end
end
