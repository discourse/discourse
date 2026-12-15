# frozen_string_literal: true

module PageObjects
  module Components
    class FormKitContainer < PageObjects::Components::Base
      attr_reader :component

      def initialize(input)
        if input.is_a?(Capybara::Node::Element)
          @component = input
        else
          @component = find(input)
        end
      end

      def has_content?(content)
        component.has_content?(content)
      end
    end

    class FormKitField < PageObjects::Components::Base
      attr_reader :component

      def initialize(input)
        if input.is_a?(Capybara::Node::Element)
          @component = input
        else
          @component = find(input)
        end
      end

      def value
        case control_type
        when "input", /input-/, "password"
          own_input.value
        when "color"
          component.find("input[type='text']").value
        when "icon"
          PageObjects::Components::DIconGridPicker.new(component).value
        when "multi-select"
          picker = PageObjects::Components::SelectKit.new(component)
          picker.value
        when "d-select", "d-select-multi"
          component.find(".d-select")["data-value"]
        when "category-chooser"
          if component.has_css?(".form-kit__control-category-chooser.d-select", wait: 0)
            return UiKit::DSelect.at(category_chooser_selector).value
          end

          PageObjects::Components::SelectKit.new(category_chooser_selector).value
        when "tag-chooser"
          return tag_chooser_d_select.value if tag_chooser_d_select?

          picker = PageObjects::Components::SelectKit.new(tag_chooser_selector)
          picker.value
        when "checkbox"
          component.find("input[type='checkbox']", visible: :all).checked?
        when "menu"
          component.find(".fk-d-menu__trigger")["data-value"]
        when "select"
          PageObjects::Components::DNativeSelect.new(component.find("select")).value
        when "radio-group"
          component.find("input[type='radio']:checked", visible: :all).value
        when "composer", "textarea"
          component.find("textarea").value
        when "image"
          url = component.find(".file-uploader__preview a.lightbox", wait: 10)[:href]
          sha1 = url.match(/(\h{40})/).captures.first
          Upload.find_by(sha1:)
        when "toggle"
          component.find("button[role=\"switch\"]", visible: :all)["aria-checked"] == "true"
        end
      end

      def uncheck
        if control_type == "checkbox"
          return unless value

          component.find(".form-kit__control-checkbox-checkmark").click
        end
      end

      def check
        if control_type == "checkbox"
          return if value

          component.find(".form-kit__control-checkbox-checkmark").click
        end
      end

      def unchecked?
        if control_type != "checkbox"
          raise "'unchecked?' is only supported for control type: #{control_type}"
        end

        expect(value).to eq(false)
      end

      def checked?
        if control_type != "checkbox"
          raise "'checked?' is only supported for control type: #{control_type}"
        end

        expect(value).to eq(true)
      end

      def has_value?(expected_value)
        expect(value).to eq(expected_value)
      end

      def has_errors?(*messages)
        within component do
          messages.all? { |m| find(".form-kit__errors", text: m) }
        end
      end

      def has_no_errors?
        has_no_css?(".form-kit__errors")
      end

      def control_type
        type = component["data-control-type"]

        return type if type != "custom" && type != "select"

        # A select field renders a DSelect, select-kit's MultiSelect or a native select.
        if component.has_css?(".d-select", wait: 0)
          component.has_css?(".d-select.--multiple", wait: 0) ? "d-select-multi" : "d-select"
        elsif type == "select"
          component.has_css?(".multi-select", wait: 0) ? "multi-select" : "select"
        elsif component.has_css?(".multi-select")
          "multi-select"
        elsif component.has_css?("textarea")
          "textarea"
        else
          raise "Unknown custom control"
        end
      end

      def toggle
        case control_type
        when "checkbox"
          component.find(".form-kit__control-checkbox-checkmark").click
        when "password"
          component.find(".form-kit__control-password-toggle").click
        when "toggle"
          component.find("button[role=\"switch\"]", visible: :all).ancestor("label").click
        else
          raise "'toggle' is not supported for control type: #{control_type}"
        end
      end

      def fill_in(value)
        case control_type
        when "input", /input-/, "password"
          own_input.fill_in(with: value)
        when "color"
          component.find("input[type='text']").fill_in(with: value)
        when "textarea", "composer"
          component.find("textarea").fill_in(with: value, visible: :all)
        when "code"
          PageObjects::Components::CodeEditor.new(component).set_input(value)
        else
          raise "Unsupported control type: #{control_type}"
        end
      end

      def select(value)
        case control_type
        when "icon"
          picker = PageObjects::Components::DIconGridPicker.new(component)
          picker.expand
          picker.select_icon(value)
        when "d-select"
          d_select.select_value(value)
        when "d-select-multi"
          if component["data-control-type"] == "custom"
            # A custom field's several values are picked by name, as with its old renderer.
            picker = d_select
            picker.search(value)
            picker.select_name(value)
            picker.close
          else
            d_select.select_value(value)
          end
        when "multi-select"
          if component["data-control-type"] == "select"
            # A select field's options are data, picked by value as on its other renderers.
            selector = component.find(".form-kit__control-select.multi-select")["id"]
            picker = PageObjects::Components::SelectKit.new("#" + selector)
            picker.expand
            picker.select_row_by_value(value)
          else
            selector = component.find(".form-kit__control-custom > .multi-select")["id"]
            picker = PageObjects::Components::SelectKit.new("#" + selector)
            picker.expand
            picker.search(value)
            picker.select_row_by_name(value)
          end
          picker.collapse
        when "category-chooser"
          if component.has_css?(".form-kit__control-category-chooser.d-select", wait: 0)
            picker = UiKit::DSelect.at(category_chooser_selector)
            picker.select_value(value)
            picker.close
          else
            picker = PageObjects::Components::SelectKit.new(category_chooser_selector)
            picker.expand
            picker.select_row_by_value(value)
            picker.collapse
          end
        when "tag-chooser"
          if tag_chooser_d_select?
            picker = tag_chooser_d_select
            picker.search(value)
            picker.select_name(value)
            picker.close
            return
          end

          picker = PageObjects::Components::SelectKit.new(tag_chooser_selector)
          picker.expand
          picker.search(value)
          picker.select_row_by_name(value)
          picker.collapse
        when "select"
          PageObjects::Components::DNativeSelect.new(
            component.find(".form-kit__control-select"),
          ).select(value)
        when "menu"
          trigger = component.find(".fk-d-menu__trigger.form-kit__control-menu-trigger")
          trigger.click
          menu = find("[aria-labelledby='#{trigger["id"]}']")
          item = menu.find(".form-kit__control-menu-item[data-value='#{value}'] .btn")
          item.click
        when "radio-group"
          radio = component.find("input[type='radio'][value='#{value}']")
          radio.click
        when "question"
          value == true ? accept : refuse
        else
          raise "Unsupported control type: #{control_type}"
        end
      end

      def select_none
        if control_type == "d-select"
          component.has_css?(".d-select__clear", wait: 0) ? d_select.clear : d_select.select_none
        else
          select(PageObjects::Components::DNativeSelect::NO_VALUE_OPTION)
        end
      end

      def has_no_value?
        case control_type
        when "select"
          PageObjects::Components::DNativeSelect.new(
            component.find(".form-kit__control-select"),
          ).has_no_value?
        when "d-select"
          component.has_no_css?(".d-select[data-value]:not([data-value=''])")
        else
          raise "'has_no_value?' is not supported for control type: #{control_type}"
        end
      end

      def accept
        if control_type == "question"
          component.find(".form-kit__control-radio[value='true']").click
        else
          raise "'accept' is not supported for control type: #{control_type}"
        end
      end

      def refuse
        if control_type == "question"
          component.find(".form-kit__control-radio[value='false']").click
        else
          raise "'refuse' is not supported for control type: #{control_type}"
        end
      end

      def upload_image(image_path)
        if control_type == "image"
          attach_file(image_path) do
            component.find(".file-uploader__controls .btn.btn-default").click
          end
        else
          raise "'upload_image' is not supported for control type: #{control_type}"
        end
      end

      def has_selected_names?(*names)
        if control_type == "tag-chooser"
          if tag_chooser_d_select?
            tag_chooser_d_select.has_selected_names?(*names)
          else
            PageObjects::Components::SelectKit.new(tag_chooser_selector).has_selected_names?(*names)
          end
        else
          raise "'has_selected_names?' is only supported for control type: tag-chooser"
        end
      end

      def disabled?
        component["data-disabled"] == ""
      end

      def enabled?
        !disabled?
      end

      private

      # A field can also hold a select, which has a text input of its own.
      def own_input
        component.find(".form-kit__control-input, .form-kit__control-password")
      end

      def d_select
        select_id = Capybara::Selector::CSS.escape(component.find(".d-select")["data-select-id"])
        UiKit::DSelect.at(".d-select[data-select-id=\"#{select_id}\"]")
      end

      def category_chooser_selector
        "[data-name='#{component["data-name"]}'] .form-kit__control-category-chooser"
      end

      def tag_chooser_d_select?
        component.has_css?(".form-kit__control-tag-chooser.d-select", wait: 0)
      end

      def tag_chooser_d_select
        UiKit::DSelect.at(tag_chooser_selector)
      end

      def tag_chooser_selector
        "[data-name='#{component["data-name"]}'] .form-kit__control-tag-chooser"
      end
    end

    class FormKit < PageObjects::Components::Base
      attr_reader :component

      def initialize(component)
        @component = component
      end

      def submit
        find("#{component} button[type='submit']").click
      end

      def reset
        page.execute_script(
          "var form = arguments[0]; form.dispatchEvent(new Event('reset', { bubbles: true, cancelable: true }));",
          find(component),
        )
      end

      def has_an_alert?(message)
        within component do
          find(".form-kit__alert-message", text: message)
        end
      end

      def collection_field(collection_name, collection_index, field_name)
        FormKitField.new(
          find(
            ".form-kit__field[data-name='#{collection_name}.#{collection_index}.#{field_name}']",
          ),
        )
      end

      def field(name)
        within component do
          FormKitField.new(find(".form-kit__field[data-name='#{name}']"))
        end
      end

      def has_field_with_name?(name)
        has_css?(".form-kit__field[data-name='#{name}']")
      end

      def has_no_field_with_name?(name)
        has_no_css?(".form-kit__field[data-name='#{name}']")
      end

      def has_no_enabled_field_with_name?(name)
        has_no_css?(".form-kit__field[data-name='#{name}']:not([data-disabled])")
      end

      def container(name)
        within component do
          FormKitContainer.new(find(".form-kit__container[data-name='#{name}']"))
        end
      end

      def choose_conditional(name)
        within component do
          find("input.form-kit__control-radio[value='#{name}']", visible: :all).ancestor(
            "label",
          ).click
        end
      end
    end
  end
end
