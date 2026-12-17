# frozen_string_literal: true

module PageObjects
  module Components
    class NotificationsTracking < PageObjects::Components::Base
      attr_reader :context

      def initialize(context)
        @context = context
      end

      def toggle
        trigger.click
        self
      end

      def select_level_id(id)
        # TODO (select-kit-replacement-cleanup): Keep only the select after rollout.
        if trigger.matches_css?(".d-select", wait: 0)
          PageObjects::Components::UiKit::DSelect.at(@context).select(id)
        else
          content.find("[data-level-id='#{id}']").click
        end
        self
      end

      def select_level_name(name)
        select_level_id(NotificationLevels.all[name.to_sym])
      end

      def has_selected_level_name?(name)
        find("[data-trigger][data-identifier='#{identifier}'][data-level-name='#{name}']")
      end

      def has_selected_level_id?(id)
        find("[data-trigger][data-identifier='#{identifier}'][data-level-id='#{id}']")
      end

      def trigger
        if @context.is_a?(Capybara::Node::Element)
          @context
        else
          find(@context)
        end
      end

      def content
        find("[data-content][data-identifier='#{identifier}']")
      end

      def identifier
        trigger["data-identifier"]
      end
    end
  end
end
