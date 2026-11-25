# frozen_string_literal: true

module DiscourseWorkflows
  PublishedTrigger =
    Data.define(:workflow, :workflow_version, :trigger_node) do
      def workflow_id
        workflow.id
      end

      def workflow_version_id
        workflow_version.id
      end

      def trigger_node_id
        trigger_node["id"]
      end

      def draft?
        workflow_version.nil?
      end

      def parameters
        NodeData.parameters(trigger_node)
      end

      def node_type
        NodeData.node_type(trigger_node)
      end

      def workflow_name
        workflow_version&.name || workflow.name
      end
    end
end
