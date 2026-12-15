# frozen_string_literal: true

module Dsa
  class ModerationGuideline
    def self.selected_rule(classification)
      classification&.dig(:community_rule) if SiteSetting.dsa_reporting_enabled
    end

    def self.append_to(body, rule:, locale:, for_responders: false)
      return body unless rule

      intro =
        if for_responders
          I18n.t("system_messages.moderation_guideline_for_responders", locale:)
        else
          I18n.t("system_messages.moderation_guideline", locale:)
        end
      "#{body.rstrip}\n\n#{intro}\n\n#{disclosure(rule)}"
    end

    def self.email_text(rule:, locale:)
      title = rule.fetch(DsaStatementOfRecord::COMMUNITY_RULE_GROUND_KEY)
      explanation = rule.fetch(DsaStatementOfRecord::COMMUNITY_RULE_EXPLANATION_KEY)
      quote =
        "#{title}\n\n#{explanation}"
          .lines(chomp: true)
          .map { |line| line.empty? ? ">" : "> #{line}" }
      "#{I18n.t("system_messages.moderation_guideline", locale:)}\n\n#{quote.join("\n")}"
    end

    def self.email_html(rule:, locale:)
      intro = CGI.escapeHTML(I18n.t("system_messages.moderation_guideline", locale:))
      title = rule.fetch(DsaStatementOfRecord::COMMUNITY_RULE_GROUND_KEY)
      title = CGI.escapeHTML(title.gsub("\r\n", "\n")).gsub("\n", "<br>")
      "<p>#{intro}</p><blockquote><p><strong>#{title}</strong></p>#{explanation_html(rule)}</blockquote>"
    end

    def self.disclosure(rule)
      ground = rule.fetch(DsaStatementOfRecord::COMMUNITY_RULE_GROUND_KEY).gsub(/\r?\n/, " ")
      %(<details class="moderation-guideline"><summary>#{CGI.escapeHTML(ground)}</summary>#{explanation_html(rule)}</details>)
    end
    private_class_method :disclosure

    def self.explanation_html(rule)
      rule
        .fetch(DsaStatementOfRecord::COMMUNITY_RULE_EXPLANATION_KEY)
        .gsub("\r\n", "\n")
        .split(/\n{2,}/)
        .map { |paragraph| "<p>#{CGI.escapeHTML(paragraph).gsub("\n", "<br>")}</p>" }
        .join
    end
    private_class_method :explanation_html
  end
end
