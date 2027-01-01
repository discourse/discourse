# frozen_string_literal: true

module Email
  class Cleaner
    SAFE_FALLBACK_HEADERS = %w[
      Return-Path
      Date
      From
      To
      Cc
      Subject
      Message-ID
      In-Reply-To
      References
      MIME-Version
    ].freeze
    private_constant :SAFE_FALLBACK_HEADERS

    def initialize(mail, remove_attachments: true, truncate: true, rejected: false)
      @mail = Mail.new(mail)
      @mail.charset = "UTF-8"
      # The default sort order may incorrectly put postscripts to the message
      # (e.g. such as those that might be appended by mailing lists as in
      # https://meta.discourse.org/t/377793/21) ahead of "real content"
      #
      # default is: "text/plain", "text/enriched", "text/html", "multipart/alternative"
      @mail.body.set_sort_order([])
      @remove_attachments = remove_attachments
      @truncate = truncate
      @rejected = rejected
    end

    def execute
      Email::Receiver.ensure_shallow_mime_structure!(@mail)
      clean_parts!
      result = remove_null_byte(@mail.to_s)
      Email::Receiver.ensure_shallow_mime_structure!(Mail.new(result))
      result
    rescue Email::Receiver::MaxMimeDepthExceededError, Email::Receiver::MaxMimePartsExceededError
      safe_fallback_raw
    end

    def self.delete_rejected!
      IncomingEmail.delete_by(
        "rejection_message IS NOT NULL AND created_at < ?",
        SiteSetting.delete_rejected_email_after_days.days.ago,
      )
    end

    private

    def clean_parts!
      pending = [@mail]

      until pending.empty?
        part = pending.pop

        if part.multipart? && part.parts.any?
          if @remove_attachments
            part.parts.delete_if(&:attachment?)
            if part.parts.empty?
              part.content_transfer_encoding = nil
              part.body = ""
              next
            end
          end

          pending.concat(part.parts.reverse)
          next
        end

        truncate_part!(part) if @truncate
      end
    end

    def truncate_part!(part)
      content =
        if part.multipart? || !Mail::Encodings.defined?(part.body.encoding)
          part.body.raw_source
        else
          part.body.decoded
        end
      return if content.length <= truncate_limit

      # let the serialiser re-encode it with an appropriate format - leaving
      # the original one set tells Mail that the content is *already* encoded
      part.content_transfer_encoding = nil
      part.body = content.truncate(truncate_limit, omission: "")
    end

    def truncate_limit
      @rejected ? SiteSetting.raw_rejected_email_max_length : SiteSetting.raw_email_max_length
    end

    def remove_null_byte(message)
      message.gsub!("\x00", "")
      message
    end

    def safe_fallback_raw
      fallback = Mail.new
      SAFE_FALLBACK_HEADERS.each do |name|
        field = Array(@mail.header[name]).first
        fallback[name] = field.value.to_s.scrub.gsub(/[\r\n\x00]/, " ") if field
      end
      fallback.content_type = "text/plain; charset=UTF-8"
      fallback.body = ""
      remove_null_byte(fallback.to_s)
    end
  end
end
