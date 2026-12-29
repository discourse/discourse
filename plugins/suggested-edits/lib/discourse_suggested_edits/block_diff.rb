# frozen_string_literal: true

module DiscourseSuggestedEdits
  # Lists the runs of consecutive blocks that differ between two versions, as
  # positions in the first one.
  module BlockDiff
    def self.changed_runs(before, after)
      position = 0
      ONPDiff
        .new(before, after)
        .paragraph_diff
        .chunk { |_, operation| operation != :common }
        .filter_map do |changed, blocks|
          start = position
          consumed_positions, insertion_anchors = [], []
          blocks.each do |_, operation|
            if operation == :add
              insertion_anchors << position
            else
              consumed_positions << position if operation == :delete
              position += 1
            end
          end
          next if !changed

          { blocks:, start:, finish: position, consumed_positions:, insertion_anchors: }
        end
    end
  end
end
