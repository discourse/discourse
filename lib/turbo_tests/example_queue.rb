# frozen_string_literal: true

module TurboTests
  class ExampleQueue
    attr_reader :files

    def initialize(files)
      @files = files.dup
      @available = {}
      @discovering = 0
    end

    def next_assignment(worker_id:, preferred_file:)
      if assignment = claim_example(preferred_file, worker_id)
        assignment
      elsif file = @files.shift
        @discovering += 1
        { type: "discover", file: }
      else
        @available.each_key do |available_file|
          assignment = claim_example(available_file, worker_id)
          return assignment if assignment
        end
        :wait if @discovering.positive?
      end
    end

    def discovered(file:, assignments:, worker_id:)
      @discovering -= 1
      return if assignments.empty?

      @available[file] = assignments.map do |example_id, fingerprint, ambiguous|
        [example_id, fingerprint, ambiguous ? worker_id : nil]
      end
    end

    def pending_examples
      @available.values.sum(&:size)
    end

    def first_pending_examples(limit)
      @available.each_value.lazy.flat_map(&:itself).map(&:first).first(limit)
    end

    private

    def claim_example(file, worker_id)
      examples = @available[file]
      index = examples&.index { |_, _, owner| !owner || owner == worker_id }
      return unless index

      example_id, fingerprint = examples.delete_at(index)
      @available.delete(file) if examples.empty?
      { type: "example", file:, example_id:, fingerprint: }
    end
  end
end
