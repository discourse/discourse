# frozen_string_literal: true

module EmailControllerHelper
  class UnknownEmailUnsubscriber < BaseEmailUnsubscriber
    def one_click_params
      {}
    end
  end
end
