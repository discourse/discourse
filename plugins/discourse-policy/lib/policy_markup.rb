# frozen_string_literal: true

module DiscoursePolicy
  module PolicyMarkup
    QUOTED_CONTENT = %r{\[/(?:quote|chat)\]}i
    EMBEDDED_CONTENT = "blockquote, .onebox, .chat-transcript"
    ATTRIBUTE_SEPARATORS = /[[:space:]\uFEFF,=\[\]"'«»“”‘’„‚‹›]+/

    def self.quotes_others?(raw)
      raw.to_s.match?(QUOTED_CONTENT)
    end

    def self.submitted_policy(raw)
      marker = "tag#{SecureRandom.hex}"
      policy = rendered_policies(raw.gsub(/\[policy(?=\s)/i) { |tag| "#{tag} #{marker}=1" }).first
      policy if policy&.key?("data-#{marker}")
    end

    def self.rendered_policies(raw)
      return [] if !raw.to_s.match?(/policy/i)

      policy_nodes(Nokogiri::HTML5.fragment(PrettyText.cook(raw, {})))
    end

    def self.policy_nodes(doc)
      doc.css("div.policy").select { |node| node.ancestors(EMBEDDED_CONTENT).none? }
    end

    def self.mentions_policy_for?(raw, group_names)
      CGI
        .unescapeHTML(raw.to_s)
        .delete("\\")
        .downcase
        .each_line
        .any? do |line|
          _, tag, attributes = line.partition("[policy")
          tag.present? &&
            (group_names.map(&:downcase) - attributes.split(ATTRIBUTE_SEPARATORS)).empty?
        end
    end
  end
end
