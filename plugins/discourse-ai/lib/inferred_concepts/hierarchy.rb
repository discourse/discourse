# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    module Hierarchy
      MAX_AUTO_DEPTH = 3 # 0-indexed: allows up to 4 levels (L1-L4)
      INVERSION_MIN_USAGE = 20
      INVERSION_MAX_RATIO = 2.0
      MAX_WALK_DEPTH = 32

      module_function

      def ancestors_for(concept_ids)
        ids = Array(concept_ids).compact.map(&:to_i).uniq
        return {} if ids.empty?

        initial_parents = InferredConcept.where(id: ids).pluck(:id, :parent_id).to_h
        nodes_by_id = {}

        pending = initial_parents.values.compact.uniq
        hops = 0

        while pending.any? && hops < MAX_WALK_DEPTH
          hops += 1
          rows = InferredConcept.where(id: pending).pluck(:id, :name, :status, :parent_id)
          next_pending = []

          rows.each do |id, name, status, parent_id|
            nodes_by_id[id] = {
              id: id,
              name: name,
              status: InferredConcept.statuses.key(status) || status.to_s,
              parent_id: parent_id,
            }
            next_pending << parent_id if parent_id.present? && !nodes_by_id.key?(parent_id)
          end

          pending = next_pending.uniq
        end

        ids.index_with do |concept_id|
          chain = []
          visited = Set[concept_id]
          current_id = initial_parents[concept_id]

          while current_id.present? && !visited.include?(current_id) && chain.size < MAX_WALK_DEPTH
            node = nodes_by_id[current_id]
            break if node.nil?

            visited << current_id
            chain << { id: node[:id], name: node[:name], status: node[:status] }
            current_id = node[:parent_id]
          end

          chain.reverse
        end
      end

      def depths_for(concept_ids)
        ancestors_for(concept_ids).transform_values(&:size)
      end

      def depth_of(concept_id)
        return 0 if concept_id.blank?

        depths_for([concept_id])[concept_id.to_i] || 0
      end

      def subtree_height(concept_id)
        return 0 if concept_id.blank?

        visited = Set[concept_id.to_i]
        frontier = [concept_id.to_i]
        height = 0

        while frontier.any? && height < MAX_WALK_DEPTH
          children =
            InferredConcept
              .where(parent_id: frontier)
              .where.not(status: :retired)
              .pluck(:id)
              .reject { |id| visited.include?(id) }

          break if children.empty?

          visited.merge(children)
          frontier = children
          height += 1
        end

        height
      end

      def clamp_parent_for_depth(parent, max_depth: MAX_AUTO_DEPTH)
        return nil if parent.nil? || parent.retired? || max_depth <= 0

        chain = ancestors_for([parent.id])[parent.id] || []
        return parent if chain.size < max_depth

        target_index = max_depth - 1
        while target_index >= 0
          candidate = chain[target_index]
          if candidate && candidate[:status] != "retired"
            found = InferredConcept.where.not(status: :retired).find_by(id: candidate[:id])
            return found if found
          end
          target_index -= 1
        end

        nil
      end

      def usage_inversion?(concept_usage:, parent_usage:)
        usage = concept_usage.to_i
        parent = [parent_usage.to_i, 0].max
        usage >= INVERSION_MIN_USAGE && usage > parent * INVERSION_MAX_RATIO
      end
    end
  end
end
