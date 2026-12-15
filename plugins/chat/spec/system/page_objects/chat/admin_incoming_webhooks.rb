# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminIncomingWebhooks < PageObjects::Pages::Base
      def visit
        page.visit("/admin/plugins/chat/hooks")
        self
      end

      def click_new
        find(".admin-incoming-webhooks-new").click
      end

      # TODO (select-kit-replacement-cleanup): Remove the legacy branches after rollout.
      def open_channels
        if SiteSetting.enable_new_select_controls
          channel_select.open
        else
          channel_select.expand
        end
      end

      def has_channel_option?(channel)
        if SiteSetting.enable_new_select_controls
          has_css?(channel_select.in_panel("[role='option'][data-value='#{channel.id}']"))
        else
          channel_select.has_option_value?(channel.id)
        end
      end

      def has_no_channel_option?(channel)
        if SiteSetting.enable_new_select_controls
          has_no_css?(channel_select.in_panel("[role='option'][data-value='#{channel.id}']"))
        else
          channel_select.has_no_option_value?(channel.id)
        end
      end

      def search_channels(term)
        channel_select.search(term)
      end

      def pick_channel(channel)
        if SiteSetting.enable_new_select_controls
          channel_select.select_value(channel.id)
        else
          channel_select.select_row_by_value(channel.id)
          channel_select.collapse
        end
      end

      def channel_select
        if SiteSetting.enable_new_select_controls
          PageObjects::Components::UiKit::DSelect.at("[data-name='chat_channel_id'] .d-select")
        else
          PageObjects::Components::SelectKit.new(".chat-channel-chooser")
        end
      end

      def form
        PageObjects::Components::FormKit.new(".discourse-chat-incoming-webhooks .form-kit")
      end

      def list_row(webhook_id)
        find(".incoming-chat-webhooks-row[data-webhook-id='#{webhook_id}']")
      end
    end
  end
end
