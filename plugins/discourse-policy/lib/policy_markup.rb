# frozen_string_literal: true

module DiscoursePolicy
  module PolicyMarkup
    QUOTED_CONTENT = %r{\[/(?:quote|chat)\]}i
    ENTITY = /&#?[a-z0-9]+;?/i
    EMBEDDED_CONTENT = "blockquote, .onebox, .chat-transcript"

    def self.quotes_others?(raw)
      raw.to_s.match?(QUOTED_CONTENT)
    end

    def self.submitted_policy(raw)
      marker = "tag#{SecureRandom.hex}"
      policy =
        rendered_policies(raw.to_s.gsub(/\[policy(?=\s)/i) { |tag| "#{tag} #{marker}=1" }).first
      policy if policy&.key?("data-#{marker}")
    end

    def self.rendered_policies(raw)
      return [] if !raw.to_s.match?(/policy/i)

      policy_nodes(Nokogiri::HTML5.fragment(PrettyText.cook(raw, {})))
    end

    def self.policy_nodes(doc)
      doc.css("div.policy").select { |node| node.ancestors(EMBEDDED_CONTENT).none? }
    end

    def self.tag_count(raw)
      raw.to_s.each_line.sum do |line|
        text = line.gsub(ENTITY) { |entity| Nokogiri::HTML5.fragment(entity).text }
        text = text.scrub("").delete("\\").downcase
        text.rpartition("group").first.scan("[policy").size
      end
    end
  end
end
