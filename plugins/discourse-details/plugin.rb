# frozen_string_literal: true

# name: discourse-details
# about: Adds collapsible `[details]` sections to posts
# version: 0.4
# authors: Régis Hanol
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-details

enabled_site_setting :details_enabled

register_asset "stylesheets/details.scss"

module ::DiscourseDetails
  MAX_NESTING_DEPTH = 10
end

after_initialize do
  validate(:post, :validate_details_nesting_depth) do
    limit = DiscourseDetails::MAX_NESTING_DEPTH
    return unless raw_changed?
    return unless raw.match?(/\[details(?==|\]|\s)|<details\b/i)

    too_deep =
      Nokogiri::HTML5
        .fragment(PrettyText.cook(raw))
        .css("details")
        .any? { |details| details.ancestors("details").size >= limit }

    errors.add(:base, I18n.t("details.max_nesting_depth_exceeded", max_depth: limit)) if too_deep
  end

  reloadable_patch do
    Email::Styles.register_plugin_style do |fragment|
      # remove all elided content
      fragment.css("details.elided").each(&:remove)

      # replace all details with their summary in emails
      fragment
        .css("details")
        .each do |details|
          summary = details.css("summary")
          if summary && summary[0]
            summary = summary[0]
            if summary && summary.respond_to?(:name)
              summary.name = "p"
              details.replace(summary)
            end
          end
        end
    end
  end

  on(:reduce_cooked) do |fragment, post|
    fragment
      .css("details")
      .each do |el|
        text = el.css("summary").text
        link = fragment.document.create_element("a")
        link["href"] = post&.url.presence || Discourse.base_url
        link.content = I18n.t("details.excerpt_details")
        if el.parent == fragment && el.matches?(".moderation-guideline")
          paragraph = fragment.document.create_element("p", "#{text} ")
          paragraph.add_child(link)
          el.replace(paragraph)
        else
          el.replace CGI.escapeHTML(text) + " " + link.to_html
        end
      end
  end
end
