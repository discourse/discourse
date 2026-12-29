# frozen_string_literal: true

module EmbedHelper
  def embed_post_date_title(dt)
    dt.strftime I18n.t("datetime_formats.formats.long")
  end

  def embed_post_date(dt)
    current = Time.now

    if dt >= 1.day.ago
      distance_of_time_in_words(dt, current)
    else
      if dt.year == current.year
        dt.strftime I18n.t("datetime_formats.formats.short_no_year")
      else
        dt.strftime I18n.t("datetime_formats.formats.no_day")
      end
    end
  end

  def get_html(post)
    cooked = post.cooked.presence
    if cooked.nil? && post.action_code.present?
      cooked = I18n.t("js.action_codes.#{post.action_code}", when: nil).humanize
    end

    raw PrettyText.format_for_email(cooked, post)
  end
end
