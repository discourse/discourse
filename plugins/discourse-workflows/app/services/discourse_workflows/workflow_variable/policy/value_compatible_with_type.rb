# frozen_string_literal: true

module DiscourseWorkflows
  class WorkflowVariable::Policy::ValueCompatibleWithType < Service::PolicyBase
    delegate :params, to: :context, private: true

    def call
      DiscourseWorkflows::Variable.value_valid_for_type?(
        value:,
        variable_type: params.variable_type,
        type_options: params.type_options,
      )
    end

    def reason
      key = new_value? ? "invalid_value" : "incompatible_value_for_new_type"
      I18n.t("discourse_workflows.errors.workflow_variable.#{key}")
    end

    private

    # A value sent with the definition replaces the stored one, so only it has
    # to fit the new type.
    def new_value?
      !params.value.nil?
    end

    def value
      new_value? ? params.value : context[:variable]&.value
    end
  end
end
