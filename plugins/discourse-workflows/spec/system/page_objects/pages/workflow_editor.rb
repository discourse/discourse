# frozen_string_literal: true

module PageObjects
  module Pages
    module DiscourseWorkflows
      class WorkflowEditor < PageObjects::Pages::Base
        WORKFLOWS_PATH = "/admin/plugins/discourse-workflows/workflows"

        def visit_new
          page.visit("#{WORKFLOWS_PATH}/new")
          self
        end

        def visit(workflow_id)
          page.visit("#{WORKFLOWS_PATH}/#{workflow_id}")
          self
        end

        def visit_node(workflow, node_id)
          page.visit(node_path(workflow, node_id))
          self
        end

        def close_node_configurator
          find(".workflows-configurator-modal__close").click
          self
        end

        def add_tag(tag)
          find(".workflows-tags-editor__manage").click
          pick_option(".workflows-tags-editor", tag, legacy: ".list-setting", search: tag)
          find(".workflows-tags-editor__done").click
          self
        end

        def has_header_tag?(tag)
          page.has_css?(".workflows-tags-editor .d-table-badge", text: tag)
        end

        def rename_configured_node(name)
          find(".workflows-configurator-modal__name").click
          find(".workflows-configurator-modal__name-input").fill_in(with: name)
          find(".workflows-configurator-modal__save-name").click
          self
        end

        def has_node_configurator?(name: nil)
          if name
            page.has_css?(
              ".workflows-configurator-modal .workflows-configurator-modal__name",
              exact_text: name,
            )
          else
            page.has_css?(".workflows-configurator-modal")
          end
        end

        def has_no_node_configurator?
          page.has_no_css?(".workflows-configurator-modal")
        end

        def has_combined_topic_tag_fields?
          page.has_css?(
            "[data-name='add_tag_names'] .mini-tag-chooser, [data-name='add_tag_names'] .d-select-tag",
          ) &&
            page.has_css?(
              "[data-name='remove_tag_names'] .mini-tag-chooser, [data-name='remove_tag_names'] .d-select-tag",
            ) && page.has_no_css?("[data-name='replace_tag_names']") &&
            page.has_no_css?("[data-name='operation']")
        end

        def select_topic_tag_mode(mode)
          PageObjects::Components::FormKitField.new(".form-kit__field[data-name='mode']").select(
            mode,
          )
          self
        end

        def set_tagged_topic(topic)
          find("[data-name='topic_id'] input[type='text']").fill_in(with: topic.id)
          self
        end

        def add_replacement_tag(tag)
          pick_option(
            "[data-name='replace_tag_names']",
            tag.id,
            legacy: ".mini-tag-chooser",
            search: tag.name,
          )
          self
        end

        def has_replacement_topic_tag_fields?
          page.has_css?(
            "[data-name='mode'] option:checked[value='replace'], [data-name='mode'] .d-select[data-value='replace']",
            visible: :all,
          ) &&
            page.has_css?(
              "[data-name='replace_tag_names'] .mini-tag-chooser, [data-name='replace_tag_names'] .d-select",
            ) &&
            page.has_css?(
              "[data-name='replace_tag_names']",
              text: I18n.t("js.discourse_workflows.topic_tags.replace_tag_names_description"),
            ) && page.has_no_css?("[data-name='add_tag_names']") &&
            page.has_no_css?("[data-name='remove_tag_names']")
        end

        def has_replacement_tag?(tag)
          has_picked_option?("[data-name='replace_tag_names']", tag.name)
        end

        def has_legacy_topic_tag_fields?
          page.has_css?(
            "[data-name='operation'] .cm-wf-reference-pill__path",
            exact_text: "operation",
          ) &&
            page.has_css?(
              "[data-name='tag_names'] .mini-tag-chooser, [data-name='tag_names'] .d-select",
            ) && page.has_no_css?("[data-name='add_tag_names']") &&
            page.has_no_css?("[data-name='remove_tag_names']")
        end

        def has_saved_node_configuration?
          page.has_css?(".workflows-configurator-modal__save-status--saved")
        end

        def move_form_field_up(label)
          actions = I18n.t("js.form_definition.field_actions", label:)
          find(".form-definition-editor__field-actions") do |group|
            group["aria-label"] == actions
          end.find("[data-field-action='up']").click
          self
        end

        def move_last_choice_up
          PageObjects::Components::ReorderableList.new(
            ".form-definition-editor__questions .d-reorderable-list__row:last-child",
          ).move(:up)
          self
        end

        def set_form_field_required(label, required:)
          find(:button, I18n.t("js.form_definition.field_attributes", label:)).click
          find("[data-field-attribute='required'][aria-pressed='#{!required}']").click
          self
        end

        def has_requirement_badge?(text)
          page.has_css?(".form-definition-editor__requirement", exact_text: text)
        end

        def press_requirement_badge(label, key)
          name = I18n.t("js.form_definition.required_response", label:)
          find(".form-definition-editor__requirement") do |badge|
            badge["aria-label"] == name
          end.send_keys(key)
          self
        end

        def has_type_before_label?
          page.has_css?(
            ".form-definition-editor__question:first-child [data-name$='.field_type'] + [data-name$='.field_label']",
          )
        end

        def has_no_form_field_requirement_toggle?
          page.has_no_css?(".form-definition-editor__question [data-name$='.required']")
        end

        def has_first_form_field?(label)
          actions = I18n.t("js.form_definition.field_actions", label:)
          page.has_css?(
            ".form-definition-editor__question:first-child .form-definition-editor__field-actions",
          ) { |group| group["aria-label"] == actions }
        end

        def add_data_table_column(name)
          PageObjects::Components::DMenu.new(
            ".workflows-data-table-columns .workflows-property-engine__add-attrs-btn",
          ).expand
          find(".dropdown-menu__item .btn-transparent", exact_text: name).click
          self
        end

        def fill_data_table_column(name, with:)
          # FormKitField#fill_in is ambiguous here: the Plain/Dynamic toggle adds radio inputs.
          find("#{data_table_column_selector(name)} input.form-kit__control-input").fill_in(with:)
          self
        end

        def remove_data_table_column(name)
          find(
            "#{data_table_column_selector(name)} .workflows-property-engine__collection-delete",
          ).click
          self
        end

        def has_data_table_column?(name)
          page.has_css?(data_table_column_selector(name))
        end

        def clear_data_table_column_expression(name)
          within(data_table_column_selector(name)) do
            expression_editor = ExpressionEditor.new
            length = expression_editor.editor_text.length
            expression_editor.type_in_editor("").move_cursor_and_delete(length, length)
          end
          find(".workflows-data-table-columns .form-kit__section-title").click
          self
        end

        def has_data_table_column_error?(name, message)
          data_table_column_field(name).has_errors?(message)
        end

        def has_no_data_table_column?(name)
          page.has_css?(".workflows-data-table-columns") &&
            page.has_no_css?(data_table_column_selector(name))
        end

        def add_status_filter(status)
          pick_option("[data-name='statuses']", status, legacy: ".multi-select")
          self
        end

        def has_status_filter?(status)
          has_picked_option?("[data-name='statuses']", status)
        end

        def filter_topics_by_category(category)
          pick_option("[data-name='category_ids']", category.id, legacy: ".category-selector")
          self
        end

        def filter_by_topic(topic)
          pick_option(
            "[data-name='topic_ids']",
            topic.id,
            legacy: ".topic-selector",
            search: topic.id.to_s,
          )
          self
        end

        def has_topic_filter?(topic)
          has_picked_option?("[data-name='topic_ids']", topic.title)
        end

        def has_fixed_topic_filters?(category)
          has_picked_option?("[data-name='category_ids']", category.name) &&
            page.has_css?("[data-name='include_subcategories']") &&
            page.has_css?(
              "[data-name='tag_names'] .mini-tag-chooser, [data-name='tag_names'] .d-select",
            ) && page.has_no_css?("[data-name='statuses']")
        end

        def filter_reviewable_type(type)
          pick_option("[data-name='reviewable_types']", type, legacy: ".multi-select")
          self
        end

        def has_fixed_reviewable_filter?(type)
          has_picked_option?("[data-name='reviewable_types']", type) &&
            page.has_no_css?("[data-name='statuses']")
        end

        def has_workflow_path?(workflow)
          page.has_current_path?(workflow_path(workflow))
        end

        def has_node_path?(workflow, node_id)
          page.has_current_path?(node_path(workflow, node_id))
        end

        def edit_name(name)
          find(".workflows-editable-title__text").click
          find(".workflows-editable-title__input").fill_in(with: name)
          find(".workflows-editable-title__input").send_keys(:return)
          self
        end

        def has_name?(name)
          page.has_css?(".workflows-editable-title__text", exact_text: name)
        end

        def publish
          click_button(I18n.t("js.discourse_workflows.publish"))
          page.has_no_button?(I18n.t("js.discourse_workflows.publish"))
          self
        end

        def has_node_count?(count)
          page.has_css?(".workflow-rete-node", count: count)
        end

        def has_no_node_count?(count)
          page.has_no_css?(".workflow-rete-node", count: count)
        end

        def has_node?(label)
          page.has_css?(".workflow-rete-node__label", text: label)
        end

        def click_add_node
          find(".workflows-canvas__add-node-btn").click
          self
        end

        def click_empty_state_add_node
          first(".workflows-canvas__empty-state-trigger").click
          self
        end

        def has_empty_state_add_node?
          page.has_css?(".workflows-canvas__empty-state-trigger")
        end

        NODE_TYPE_LABELS = {
          "trigger:topic_closed" => "Topic closed",
          "trigger:topic_reopened" => "Topic reopened",
          "trigger:reviewable_rejected" => "Review item rejected",
          "trigger:post_created" => "Post created",
          "trigger:topic_created" => "Topic created",
          "trigger:webhook" => "Webhook",
          "trigger:manual" => "Manual trigger",
          "trigger:stale_topic" => "Stale topic",
          "trigger:schedule" => "Schedule",
          "condition:if" => "If",
          "condition:filter" => "Filter",
          "action:topic_tags" => "Topic tags",
          "action:code" => "Code",
          "action:create_board" => "Create board",
          "action:create_board_column" => "Create board column",
          "action:topic" => "Topic",
          "action:post" => "Post",
          "action:set_fields" => "Set fields",
          "action:split_out" => "Split Out",
          "action:http_request" => "HTTP Request",
          "action:data_table" => "Data Table",
          "flow:loop_over_items" => "Loop Over Items",
        }.freeze

        NODE_TYPE_OPERATION_LABELS = {
          "action:badge" => {
            "grant" => "Grant badge",
            "revoke" => "Revoke badge",
          },
          "action:group" => {
            "add" => "Add to group",
            "remove" => "Remove from group",
            "get" => "Get group",
            "check_membership" => "Check membership",
          },
          "action:data_table" => {
            "insert" => "Insert",
            "get" => "Get",
            "update" => "Update",
            "delete" => "Delete",
            "upsert" => "Upsert",
          },
          "action:topic" => {
            "create" => "Create topic",
            "get" => "Get topic",
            "list" => "Get topic list",
          },
          "action:post" => {
            "create" => "Create post",
            "edit" => "Edit post",
            "get" => "Get post",
            "list" => "List posts",
          },
        }.freeze

        def select_node_type(identifier, operation: nil)
          label = NODE_TYPE_LABELS.fetch(identifier, identifier)
          find(".workflows-node-panel__search-input").fill_in(with: label)
          find(".workflows-node-panel__item-name", exact_text: label).click
          if operation
            operation_label = NODE_TYPE_OPERATION_LABELS.dig(identifier, operation) || operation
            find(".workflows-node-panel__item-name", text: operation_label).click
          end
          self
        end

        def double_click_node(index)
          all(".workflow-rete-node", minimum: index + 1)[index].double_click
          self
        end

        def has_connection_count?(count)
          page.has_css?(".workflow-connection", count: count)
        end

        def has_condition_port_labels?
          page.has_css?(".workflow-rete-node__port-pill", text: "true", wait: 10) &&
            page.has_css?(".workflow-rete-node__port-pill", text: "false", wait: 10)
        end

        def has_publish_banner?
          page.has_css?(".workflows-publish-banner")
        end

        def has_no_publish_banner?
          page.has_no_css?(".workflows-publish-banner")
        end

        def click_publish
          find(".workflows-publish-banner__btn.btn-primary").click
          self
        end

        def click_discard
          find(".workflows-publish-banner__btn.btn-default").click
          self
        end

        private

        # Picks a value with the new select, or with the old one matching `legacy`.
        def pick_option(container, value, legacy:, search: nil)
          if find("#{container} .d-select, #{container} #{legacy}").matches_css?(
               ".d-select",
               wait: 0,
             )
            select = PageObjects::Components::UiKit::DSelect.at("#{container} .d-select")
            select.open
            select.search(search) if search
            select.select(value)
            select.close
          else
            select = PageObjects::Components::SelectKit.new("#{container} #{legacy}")
            select.expand
            select.search(search) if search
            select.select_row_by_value(value)
          end
        end

        def has_picked_option?(container, name)
          if first("#{container} :is(.d-select, .select-kit)").matches_css?(".d-select", wait: 0)
            return(
              PageObjects::Components::UiKit::DSelect.at("#{container} .d-select").has_chip_name?(
                name,
              )
            )
          end
          page.has_css?("#{container} .select-kit-header", text: name)
        end

        def data_table_column_selector(name)
          ".workflows-data-table-columns__column[data-column-name='#{name}']"
        end

        def data_table_column_field(name)
          PageObjects::Components::FormKitField.new(
            find("#{data_table_column_selector(name)} .form-kit__field"),
          )
        end

        def workflow_path(workflow)
          "#{WORKFLOWS_PATH}/#{workflow.id}"
        end

        def node_path(workflow, node_id)
          "#{workflow_path(workflow)}/nodes/#{ERB::Util.url_encode(node_id)}"
        end
      end
    end
  end
end
