# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminAiAgent < PageObjects::Pages::Base
      def visit_list
        page.visit("/admin/plugins/discourse-ai/ai-agents")
        self
      end

      def visit_edit(agent)
        page.visit("/admin/plugins/discourse-ai/ai-agents/#{agent.id}/edit")
        self
      end

      def open_duplicate_menu
        page.find("button.duplicate-agent-menu-trigger").click
        self
      end

      def filter_duplicates(value)
        page.find("[data-test-duplicate-agent-filter]").fill_in(with: value)
        self
      end

      def duplicate_from_list(name)
        page.find("[data-test-duplicate-agent-option]", text: name).click
        self
      end

      def has_duplicate_option?(name)
        page.has_css?("[data-test-duplicate-agent-option]", text: name)
      end

      def has_no_duplicate_option?(name)
        page.has_no_css?("[data-test-duplicate-agent-option]", text: name)
      end

      def duplicate
        page.find(".ai-agent-editor__duplicate").click
        self
      end

      def has_floating_actions?
        page.has_css?(".form-kit__actions.is-floating")
      end

      def has_no_floating_actions?
        page.has_no_css?(".form-kit__actions.is-floating")
      end

      def has_form_field_value?(name, value)
        page.has_field?(name, with: value)
      end

      def has_agent_enabled_state?(enabled)
        page.has_css?(
          ".form-kit__field[data-name='enabled'] button[role='switch'][aria-checked='#{enabled}']",
          visible: :all,
        )
      end

      def has_agent_user?(username = nil)
        options = username ? { text: username } : {}
        page.has_css?(".ai-agent-editor__ai_bot_user a", **options)
      end

      def has_no_agent_user?(username = nil)
        options = username ? { text: username } : {}
        page.has_no_css?(".ai-agent-editor__ai_bot_user a", **options)
      end

      def form
        @form ||= PageObjects::Components::FormKit.new("form")
      end

      def select_tool(tool_id)
        select_tools(tool_id)
      end

      def select_tools(*tool_ids)
        open_tools
        tool_ids.each { |id| page.find(".ai-agent-tools-modal input[data-tool-id='#{id}']").check }
        apply_tools
      end

      def deselect_tool(tool_id)
        open_tools
        page.find(".ai-agent-tools-modal input[data-tool-id='#{tool_id}']").uncheck
        apply_tools
      end

      def open_tools
        page.find(".ai-agent-tool-summary__manage").click
        self
      end

      def configure_tool(tool_id)
        page.find(".ai-agent-tools-modal button[data-tool-options='#{tool_id}']").click
        self
      end

      def tool_options_form
        PageObjects::Components::FormKit.new(".ai-agent-tools-modal form")
      end

      def select_forced_tools(*tool_ids, strategy:)
        open_tools
        page.find(".ai-agent-tools-modal [data-tools-view='selected']").click
        tool_ids.each do |id|
          page.find(".ai-agent-tools-modal input[data-force-tool='#{id}']").check
        end
        tool_options_form.field("forced_tool_count").select(strategy)
        apply_tools
      end

      def apply_tools
        page.find(".ai-agent-tools-modal__apply").click
        self
      end

      def has_catalog_tool?(tool_id)
        page.has_css?(".ai-agent-tools-modal input[data-tool-id='#{tool_id}']")
      end

      def has_no_catalog_tool?(tool_id)
        page.has_no_css?(".ai-agent-tools-modal input[data-tool-id='#{tool_id}']")
      end

      def show_selected_tools
        page.find(".ai-agent-tools-modal [data-tools-view='selected']").click
        self
      end

      def has_no_force_option?(tool_id)
        page.has_no_css?(".ai-agent-tools-modal input[data-force-tool='#{tool_id}']")
      end

      def has_unavailable_tool_reason?
        page.has_css?(
          ".ai-agent-tools-modal",
          text: I18n.t("js.discourse_ai.ai_agent.tools_modal.tool_unavailable"),
        )
      end

      def has_unavailable_tool_count?(count)
        page.has_css?(
          ".ai-agent-tool-summary__groups",
          text: I18n.t("js.discourse_ai.ai_agent.tool_summary.unavailable", count:),
        )
      end

      def has_selected_tool?(name)
        page.has_css?(".ai-agent-tool-summary__groups", text: name)
      end

      def has_forced_tool?(name)
        page.has_css?(".ai-agent-tool-summary__forced", text: name)
      end

      def has_no_forced_tools?
        page.has_no_css?(".ai-agent-tool-summary__forced")
      end

      def has_forced_tool_strategy?(name)
        page.has_css?(".ai-agent-tool-summary__forced-strategy", text: name)
      end

      def has_no_subagent_option?(agent)
        subagent_selector.expand
        result = subagent_selector.has_no_option_value?(agent.id)
        subagent_selector.collapse
        result
      end

      def has_subagent_selector_disabled?
        page.has_css?("#control-subagent_ids .select-kit.is-disabled")
      end

      def select_subagent(agent)
        subagent_selector.expand
        subagent_selector.select_row_by_value(agent.id)
        subagent_selector.collapse
        self
      end

      def has_selected_subagent?(agent)
        page.has_css?("#control-subagent_ids", text: agent.name)
      end

      def clear_subagents
        subagent_selector.expand
        subagent_selector.clear
        subagent_selector.collapse
        self
      end

      def has_disabled_subagent?(agent)
        page.has_css?(
          "#control-subagent_ids",
          text: I18n.t("js.discourse_ai.ai_agent.subagent_disabled", name: agent.name),
        )
      end

      def has_subagent_summary?(count)
        page.has_css?(
          ".ai-agent-editor__subagent-summary",
          text: I18n.t("js.discourse_ai.ai_agent.subagents_summary", count: count),
        )
      end

      def open_mcp_group(server)
        page.find(".ai-agent-tools-modal [data-tool-group='mcp-#{server.id}']").click
        self
      end

      def set_mcp_tool(server, name, checked:)
        page.find(mcp_tool_selector(server, name)).set(checked)
        self
      end

      def has_mcp_tool?(server, name, checked:)
        page.has_css?(
          "#{mcp_tool_selector(server, name)}#{checked ? ":checked" : ":not(:checked)"}",
        )
      end

      private

      def subagent_selector
        PageObjects::Components::SelectKit.new("#control-subagent_ids .select-kit")
      end

      def mcp_tool_selector(server, name)
        ".ai-agent-tools-modal input[data-tool-id='mcp-#{server.id}:#{name}']"
      end
    end
  end
end
