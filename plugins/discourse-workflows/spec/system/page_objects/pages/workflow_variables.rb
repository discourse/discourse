# frozen_string_literal: true

module PageObjects
  module Pages
    module DiscourseWorkflows
      class WorkflowVariables < PageObjects::Pages::Base
        BASE_PATH = "/admin/plugins/discourse-workflows/workflows"

        def visit_index(workflow_id)
          page.visit("#{BASE_PATH}/#{workflow_id}/variables")
          self
        end

        def has_variable?(key, value: nil)
          row = ".workflows-variables__row"
          return has_css?(row, text: key) if value.nil?

          has_css?(row, text: key) && find(row, text: key).has_text?(value)
        end

        def has_no_variable?(key)
          has_no_css?(".workflows-variables__row", text: key)
        end

        def has_add_variable_empty_state?
          has_css?(".workflows-empty-state")
        end

        def click_add_variable_empty_state
          find(".workflows-empty-state .btn-primary").click
          self
        end

        def click_add_variable
          find(".workflows-admin-table__toolbar .btn-primary").click
          self
        end

        def click_edit(variable)
          find("#{row_selector(variable)} .workflows-variables__edit").click
          self
        end

        def click_delete(variable)
          find("#{row_selector(variable)} .workflows-variables__menu-trigger").click
          find(".workflows-variables__delete").click
          self
        end

        def has_key_value?(value)
          modal_form.field("key").has_value?(value)
        end

        def fill_in_key(key)
          modal_form.field("key").fill_in(key)
          self
        end

        def select_type(type)
          modal_form.field("variable_type").select(type)
          self
        end

        def fill_in_value(value)
          modal_form.field("value").fill_in(value)
          self
        end

        def submit
          modal_form.submit
          self
        end

        def has_no_modal?
          has_no_css?(".workflows-variable-modal")
        end

        def has_publish_notice?
          has_css?(".workflows-variables-publish-notice")
        end

        def has_no_publish_notice?
          has_no_css?(".workflows-variables-publish-notice")
        end

        def click_publish
          find(".workflows-variables-publish-notice .btn-primary").click
          self
        end

        def click_discard
          find(".workflows-variables-publish-notice .btn-default").click
          self
        end

        private

        def modal_form
          PageObjects::Components::FormKit.new(".workflows-variable-modal form")
        end

        def row_selector(variable)
          ".workflows-variables__row[data-item-id='#{variable.id}']"
        end
      end
    end
  end
end
