# frozen_string_literal: true

module Jobs
  class GroupSmtpEmail < ::Jobs::Base
    include Skippable

    sidekiq_options queue: "critical"

    sidekiq_retry_in do |count, exception|
      # retry in an hour when SMTP server is busy
      # or use default sidekiq retry formula. returning
      # nil/0 will trigger the default sidekiq
      # retry formula
      #
      # See https://github.com/mperham/sidekiq/blob/3330df0ee37cfd3e0cd3ef01e3e66b584b99d488/lib/sidekiq/job_retry.rb#L216-L234
      case exception.wrapped
      when Net::SMTPServerBusy
        next 1.hour + (rand(30) * (count + 1))
      end
    end

    def execute(args)
      return if quit_email_early?

      args = args.with_indifferent_access

      queued_group = Group.find_by(id: args[:group_id])
      return if queued_group.blank?

      post = Post.find_by(id: args[:post_id])
      queued_email = args[:email]
      recipient_user = User.find_by_email(queued_email, primary: true)
      return skip(queued_email, nil, recipient_user, :group_smtp_post_deleted) if post.blank?

      if !queued_group.smtp_enabled
        return skip(queued_email, post, recipient_user, :group_smtp_disabled_for_group)
      end

      if !Topic.exists?(id: post.topic_id)
        return skip(queued_email, post, recipient_user, :group_smtp_topic_deleted)
      end

      # Group SMTP only notifies about regular posts, so the post may have
      # been converted into a whisper after this job was queued.
      return if post.post_type != Post.types[:regular]

      return if !post.topic.allowed_groups.exists?(id: queued_group.id)

      if args.key?(:recipient_user_ids)
        recipient_user_ids = Array(args[:recipient_user_ids])
      else
        # Jobs queued before recipient snapshots only carry addresses, so resolve
        # them against current primary addresses and drop any unknown identities.
        recipient_user_ids =
          [queued_email, *Array(args[:cc_emails])].filter_map do |email|
            User.find_by_email(email, primary: true)&.id
          end
      end

      recipients = PostAlerter.new.group_smtp_recipients(post, user_ids: recipient_user_ids)
      return if recipients.blank? || recipients[:to_address].blank?

      email = recipients[:to_address]
      recipient_user = User.find_by_email(email, primary: true)
      cc_addresses =
        recipients[:cc_addresses].filter { |address| EmailAddressValidator.valid_value?(address) }

      # Mask the email addresses of non-staged users so
      # they are not revealed unnecessarily when we are sending
      # the email notification out.
      bcc_addresses = User.not_staged.with_email(cc_addresses).pluck(:email)
      cc_addresses = cc_addresses - bcc_addresses

      mask_to_address = cc_addresses.any? || bcc_addresses.any?
      mask_to_address &&= User.not_staged.with_email([email]).exists?
      if mask_to_address
        recipient_user ||= User.find_by_email(email)
        bcc_addresses << email
        to_address = queued_group.smtp_from_address
      else
        to_address = email
      end

      # The EmailLog record created by the sender will have the raw email
      # stored, the group smtp ID, and any cc addresses recorded for later
      # cross referencing.
      message =
        GroupSmtpMailer.send_mail(
          queued_group,
          to_address,
          post,
          cc_addresses: cc_addresses,
          bcc_addresses: bcc_addresses,
          **(mask_to_address ? { recipient_user: recipient_user } : {}),
        )
      message.smtp_envelope_to = [email, *cc_addresses, *bcc_addresses].uniq if mask_to_address

      # Idempotency check – if the EmailLog already exists, do not send again.
      return if EmailLog.exists?(message_id: message.message_id)

      begin
        Email::Sender.new(message, :group_smtp, recipient_user, to_address: email).send
      rescue Net::ReadTimeout => err
        # We can't be sure if the send actually failed or if ENTER . ENTER (to end
        # the SMTP data sequence) just timed out, as is the case with Gmail occasionally,
        # where they can do this if they suspect you are sending spam.
        Discourse.warn_exception(
          err,
          message: "Got SMTP read timeout when sending group SMTP email",
          env: args,
        )
        raise err # Re-raise the error so Sidekiq's retry mechanism kicks in.
      end

      # Create an incoming email record for tracking purposes.
      begin
        IncomingEmail.create!(
          user_id: post.user_id,
          topic_id: post.topic_id,
          post_id: post.id,
          raw: message.to_s,
          subject: message.subject,
          message_id: message.message_id,
          to_addresses: [email],
          cc_addresses: message.cc,
          from_address: message.from,
          created_via: IncomingEmail.created_via_types[:group_smtp],
        )
      rescue => err
        Discourse.warn_exception(
          err,
          message: "Failed to create IncomingEmail record when sending group SMTP email",
          env: args,
        )
      end
    end

    def quit_email_early?
      SiteSetting.disable_emails == "yes" || !SiteSetting.enable_smtp
    end

    def skip(email, post, recipient_user, reason)
      create_skipped_email_log(
        email_type: :group_smtp,
        to_address: email,
        user_id: recipient_user&.id,
        post_id: post&.id,
        reason_type: SkippedEmailLog.reason_types[reason],
      )
    end
  end
end
