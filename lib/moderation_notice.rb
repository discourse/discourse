# frozen_string_literal: true

class ModerationNotice
  def self.enqueue(
    user:,
    message_type:,
    message_options:,
    post_action_type_id:,
    delay: 0,
    content_type: nil
  )
    options = message_options.dup
    for_responders = message_type.to_s == "flags_agreed_and_post_deleted_for_responders"
    locale = content_type ? user.effective_locale : SiteSetting.default_locale
    options.merge!(
      flag_reason_options(post_action_type_id:, for_responders:, content_type:, locale:),
    )
    options[:community_rule_for_responders] = true if options[:community_rule] && for_responders

    Jobs.enqueue_in(
      delay,
      :send_system_message,
      user_id: user.id,
      message_type:,
      message_options: options,
    )
  end

  def self.flag_reason_options(post_action_type_id:, for_responders:, content_type:, locale:)
    flag_types = PostActionTypeView.new
    flag_type = flag_types.types[post_action_type_id]
    prefix =
      if for_responders
        "flag_reasons.responder"
      elsif content_type
        "flag_reasons.removal.reasons"
      else
        "flag_reasons"
      end

    I18n.with_locale(locale) do
      content = I18n.t("flag_reasons.removal.#{content_type}") if content_type
      if content_type && !flag_type
        return { flag_reason: I18n.t("flag_reasons.removal.unspecified", content:) }
      end

      reason =
        I18n.t(
          "#{prefix}.#{flag_type}",
          default: (flag_types.names[post_action_type_id] unless content_type),
          base_path: Discourse.base_path,
          content:,
        )
      return { flag_reason: reason } if reason || !content_type

      {
        flag_reason:
          I18n.t(
            "flag_reasons.removal.flagged_as",
            flag_type: ReviewableScore.type_title(flag_type),
          ),
        escape_markdown_params: %w[flag_reason],
      }
    end
  end
  private_class_method :flag_reason_options
end
