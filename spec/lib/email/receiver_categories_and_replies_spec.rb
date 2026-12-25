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
