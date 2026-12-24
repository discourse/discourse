# frozen_string_literal: true

module RuboCop
  module Cop
    module Discourse
      module UiKit
        # Specs and page objects reach a DSelect through `PageObjects::Components::UiKit::DSelect`
        # instead of its markup, so a change to the markup only touches that page object. Other
        # components' rows also take the option role, so role lookups only count in files that
        # use the page object.
        #
        # @example
        #   # bad
        #   page.has_css?(".d-select__chip[data-value='1']")
        #
        #   # good
        #   select.has_chip?(1)
        class NoDSelectMarkupInSpecs < Base
          MSG_CLASS =
            "Reach DSelect parts through PageObjects::Components::UiKit::DSelect instead of their classes."
          MSG_ROLE =
            "Reach DSelect rows through PageObjects::Components::UiKit::DSelect instead of their role."

          PART_CLASS = /d-select__[a-z]/
          OPTION_ROLE = /\[role=['"]?option['"]?\]/

          def on_new_investigation
            @uses_page_object = processed_source.raw_source.include?("UiKit::DSelect")
          end

          # Interpolated strings and heredocs reach here through their literal parts. Specs write
          # invalid bytes on purpose, and matching them would raise, so they are scrubbed first.
          def on_str(node)
            value = node.value.scrub
            if value.match?(PART_CLASS)
              add_offense(node, message: MSG_CLASS)
            elsif @uses_page_object && value.match?(OPTION_ROLE)
              add_offense(node, message: MSG_ROLE)
            end
          end
        end
      end
    end
  end
end
