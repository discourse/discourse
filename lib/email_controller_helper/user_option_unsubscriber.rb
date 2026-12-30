# frozen_string_literal: true

module EmailControllerHelper
  class UserOptionUnsubscriber < BaseEmailUnsubscriber
    def prepare_unsubscribe_options(controller)
      super(controller)
      controller.instance_variable_set(
        :@unsubscribe_type_label,
        I18n.t(unsubscribe_key.unsubscribe_key_type, scope: "unsubscribe.types"),
      )
    end

    def unsubscribe(params)
      updated = super(params)

      if params[:unsubscribe_type]
        key_owner.user_option.update_columns(unsubscribed_options)
        updated = true
      end

      updated
    end

    def one_click_params
      { unsubscribe_type: true }
    end

    private

    def unsubscribed_options
      user_options = DiscoursePluginRegistry.email_unsubscribe_options.reduce(:merge)
      { user_options[unsubscribe_key.unsubscribe_key_type] => "never" }
    end
  end
end
