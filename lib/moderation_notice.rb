# frozen_string_literal: true

class ModerationNotice
  def self.enqueue(
    user:,
    message_type:,
    message_options:,
    post_action_type_id:,
    delay: 0,
    automated_flag: false
  )
    options = message_options.dup
    for_responders = message_type.to_s == "flags_agreed_and_post_deleted_for_responders"
    if options.key?(:raw_content)
      locale = user.effective_locale
      flag_type = PostActionTypeView.new.flag_types[post_action_type_id]
      flag_title = I18n.with_locale(locale) { ReviewableScore.type_title(flag_type) } if flag_type
      raw_content = options.delete(:raw_content).to_s.gsub(/\r\n?/, "\n")

      options[:flag_reason] = if automated_flag
        I18n.t("flag_reasons.removal.automated", locale:)
      elsif flag_title.present?
        I18n.t("flag_reasons.removal.flagged_as", flag_type: flag_title, locale:)
      else
        I18n.t("flag_reasons.removal.unspecified", locale:)
      end
      decision = automated_flag ? :automated_decision : :decision
      options[:decision] = I18n.t("system_messages.#{message_type}.#{decision}", locale:)
      options[:removed_content] = raw_content
        .lines(chomp: true)
        .map { |line| "    #{line}" }
        .join("\n")
      options[:escape_markdown_params] = %w[context_name flag_reason]
      options[:from_system] = true
    else
      options[:flag_reason] = flag_reason_for(post_action_type_id:, for_responders:)
    end
    options[:community_rule_for_responders] = true if options[:community_rule] && for_responders

    Jobs.enqueue_in(
      delay,
      :send_system_message,
      user_id: user.id,
      message_type:,
      message_options: options,
    )
  end

  def self.flag_reason_for(post_action_type_id:, for_responders:)
    flag_types = PostActionTypeView.new
    prefix =
      if for_responders
        "flag_reasons.responder"
      else
        "flag_reasons"
      end

    I18n.t(
      "#{prefix}.#{flag_types.types[post_action_type_id]}",
      default: flag_types.names[post_action_type_id],
      locale: SiteSetting.default_locale,
      base_path: Discourse.base_path,
    )
  end
  private_class_method :flag_reason_for
end
