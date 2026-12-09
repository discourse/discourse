# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminExternalAiAgent < Base
      AGENTS_PATH = "/admin/plugins/discourse-ai/ai-agents"
      INSTRUCTIONS = ".ai-external-agent-instructions"
      API_KEY = ".ai-external-agent-editor__api-key"
      SETUP = ".ai-external-agent-setup"
      DISCONNECT_MODAL = ".ai-external-agent-disconnect"

      def visit_connect
        page.visit("#{AGENTS_PATH}/external/new")
      end

      def visit_agent(agent)
        page.visit("#{AGENTS_PATH}/#{agent.id}/external")
      end

      def connect_form
        PageObjects::Components::FormKit.new(".ai-external-agent-connect form")
      end

      def disconnect_form
        PageObjects::Components::FormKit.new("#{DISCONNECT_MODAL} form")
      end

      def has_suggested_username?(username)
        page.has_field?("bot_username", with: username)
      end

      def has_collapsed_instructions?
        page.has_css?("#{INSTRUCTIONS} h3", text: "Instructions for your bot") &&
          page.has_no_css?("#{INSTRUCTIONS} pre")
      end

      def generated_key
        find("#{API_KEY} .generated-api-key").text
      end

      def has_no_generated_key?
        page.has_no_css?(API_KEY)
      end

      def copy_instructions
        within(INSTRUCTIONS) { click_button("Copy instructions") }
      end

      def copy_key
        within(API_KEY) { click_button("Copy API key") }
      end

      def has_setup_text?(text)
        page.has_css?(SETUP, text: text)
      end

      def enable_feature
        within(SETUP) { click_button("Enable AI bot") }
      end

      def generate_key
        within(SETUP) { click_button("Generate key") }
      end

      def talk
        within(SETUP) { click_link("Talk to this bot") }
      end

      def open_admin_grant
        within(SETUP) { find(".bot-role-actions__grant[data-role='admin']").click }
        PageObjects::Components::FormKit.new(".grant-bot-role-modal .form-kit")
      end

      def open_disconnect
        within(".ai-external-agent-settings") { click_button("Disconnect bot") }
      end

      def has_no_agent_row?(agent)
        page.has_no_css?(".ai-agent-list__row[data-agent-id='#{agent.id}']")
      end
    end
  end
end
