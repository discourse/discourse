# frozen_string_literal: true

module PageObjects
  module Components
    class BoardsWorkflowAccessControl < DAccessControl
      INPUT_GROUPS_SELECTOR = ".workflows-access-control__groups input[id$='-groups']"

      def form
        @form ||= FormKit.new(".workflows-configurator-form")
      end

      def has_mandatory_group?(id)
        form
          .field("acl")
          .component
          .has_css?(
            ".d-access-control__row.--mandatory[data-row-type='group'][data-row-id='#{id}']",
          )
      end

      def has_single_group_row?(id)
        form
          .field("acl")
          .component
          .has_css?(".d-access-control__row[data-row-type='group'][data-row-id='#{id}']", count: 1)
      end

      def fill_input_groups(ids)
        find(INPUT_GROUPS_SELECTOR).fill_in(with: ids.to_json)
      end

      def has_input_groups?(ids)
        has_field?(id: find(INPUT_GROUPS_SELECTOR)["id"], with: ids.to_json)
      end

      def input_group_permission
        DAccessControlRow.new(".workflows-access-control__input-row")
      end

      def has_no_acl_field?
        has_no_css?(".workflows-configurator-form [data-name='acl']")
      end
    end
  end
end
