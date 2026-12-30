# frozen_string_literal: true

module DiscoursePolicy
  module PolicyMarkup
    QUOTED_CONTENT = %r{\[/(?:quote|chat)\]}i
    EMBEDDED_CONTENT = "blockquote, .onebox, .chat-transcript"

    def self.quotes_others?(raw)
      raw.to_s.match?(QUOTED_CONTENT)
    end

    def self.submitted_policies(raw)
      return [] if quotes_others?(raw)

      rendered_policies(raw.to_s.gsub("<", "&lt;"))
    end

    def self.rendered_policies(raw)
      return [] if !raw.to_s.match?(/policy/i)

      policy_nodes(Nokogiri::HTML5.fragment(PrettyText.cook(raw, {})))
    end

    def self.policy_nodes(doc)
      doc.css("div.policy").select { |node| node.ancestors(EMBEDDED_CONTENT).none? }
    end
  end
end
