# frozen_string_literal: true

require "email/message_builder"

class RejectionMailer < ActionMailer::Base
  include Email::BuildEmailHelper

  DISALLOWED_TEMPLATE_ARGS = %i[
    to
    from
    base_url
    user_preferences_url
    include_respond_instructions
    html_override
    add_unsubscribe_link
    respond_instructions
    style
    body
    post_id
    topic_id
    subject
    template
    allow_reply_by_email
    private_reply
    from_alias
    literal_template_args
  ]

  TRUSTED_TEMPLATE_ARGS = %i[
    site_name
    count
    short_url
    number_of_days
    recipients_count
    max_recipients_count
    locale
  ].freeze

  # Send an email rejection message.
  #
  # template - i18n key under system_messages
  # message_from - Who to send the rejection message to
  # template_args - arguments to pass to i18n for interpolation into the message
  #     Certain keys are disallowed in template_args to avoid confusing the
  #     BuildEmailHelper. You can see the list in DISALLOWED_TEMPLATE_ARGS.
  def send_rejection(template, message_from, template_args)
    args = template_args.symbolize_keys
    if args.keys.any? { |key| DISALLOWED_TEMPLATE_ARGS.include?(key) }
      raise ArgumentError.new("Reserved key in template arguments")
    end

    if args.key?(:destination)
      args[:destination] = Array(args[:destination])
        .map { |address| address.to_s.scrub.gsub(/[\r\n]+/, " ").strip }
        .reject(&:empty?)
        .join(", ")
    end
    if args.key?(:former_title)
      args[:former_title] = args[:former_title].to_s.scrub.gsub(/[\r\n]+/, " ").strip
    end

    build_email(
      message_from,
      args.merge(
        template: "system_messages.#{template}",
        literal_template_args: args.keys - TRUSTED_TEMPLATE_ARGS,
      ),
    )
  end
end
