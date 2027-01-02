# frozen_string_literal: true

require "erb"

module EmailHelper
  def mailing_list_topic(topic, post_count)
    render(
      partial: partial_for("mailing_list_post"),
      locals: {
        topic: topic,
        post_count: post_count,
      },
    )
  end

  def mailing_list_topic_text(topic)
    url, title = extract_details(topic)
    raw(@markdown_linker.create(title, url))
  end

  def private_topic_title(topic)
    I18n.t("system_messages.private_topic_title", id: topic.id)
  end

  def email_topic_link(topic)
    url, title = extract_details(topic)
    raw "<a href='#{Discourse.base_url_no_prefix}#{url}' style='color: ##{@anchor_color}'>#{title}</a>"
  end

  def email_html_template(preview: nil, theme_email_header: "", theme_email_footer: "")
    email_preview = preview.present? ? PrettyText.cook(preview) : ""
    template = EmailStyle.new.html
    email_content = capture { yield }

    if template.exclude?("%{theme_email_header}") && template.exclude?("%{theme_email_footer}")
      email_content = "#{theme_email_header}#{email_content}#{theme_email_footer}".html_safe
    end

    slots = {
      "%{email_content}" => email_content,
      "%{theme_email_header}" => theme_email_header,
      "%{theme_email_footer}" => theme_email_footer,
      "%{email_preview}" => email_preview,
      "%{html_lang}" => html_lang,
      "%{dark_mode_meta_tags}" => dark_mode_meta_tags,
      "%{dark_mode_styles}" => dark_mode_styles,
    }
    # Expand the body only once, without interpreting placeholders in inserted content.
    template
      .gsub(/%\{\w+\}/) do |slot|
        slot == "%{email_content}" ? slots.delete(slot) { slot } : slots.fetch(slot, slot)
      end
      .html_safe
  end

  protected

  def dark_mode_meta_tags
    "
    <meta name='color-scheme' content='light dark' />
    <meta name='supported-color-schemes' content='light dark' />
    "
  end

  def dark_mode_styles
    palette = Email::DarkModePalette.colors(user: @user.is_a?(User) ? @user : nil)

    "
    <style>
      @media (prefers-color-scheme: dark) {
        html {
          background: ##{palette[:page]} !important;
        }

        h1,
        h2,
        h3,
        h4,
        h5,
        h6,
        p,
        span,
        td {
          color: inherit !important;
        }

        [data-stripped-secure-media] {
          border-color: ##{palette[:border]} !important;
        }

        [data-stripped-secure-upload] {
          border-color: ##{palette[:border]} !important;
        }

        [dm='text-color'] {
          color: ##{palette[:text]};
        }

        [dm='header'] {
          background: ##{palette[:page]} !important;
        }

        [dm='topic-body'] {
          background: ##{palette[:page]} !important;
          border-bottom: 1px solid ##{palette[:border]} !important;
        }

        [dm='triangle'] {
          border-top-color: ##{palette[:page]} !important;
        }

        [dm='body'] {
          background: ##{palette[:body]} !important;
          color: ##{palette[:text]} !important;
        }

        [dm='body_primary'] {
          background: ##{palette[:accent]} !important;
          color: ##{palette[:text]} !important;
        }

        code,
        pre code,
        blockquote {
          background: ##{palette[:surface]} !important;
          border-color: ##{palette[:border]} !important;
          color: ##{palette[:text]} !important;
        }

        a {
          color: ##{palette[:link]} !important;
        }

        [dm='accent-link'] {
          color: #{SiteSetting.email_accent_fg_color} !important;
        }
      }
    </style>
    "
  end

  def extract_details(topic)
    if SiteSetting.private_email?
      [topic.slugless_url, private_topic_title(topic)]
    else
      [topic.relative_url, format_topic_title(topic.title)]
    end
  end

  def partial_for(name)
    SiteSetting.private_email? ? "email/secure_#{name}" : "email/#{name}"
  end
end
