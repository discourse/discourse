# frozen_string_literal: true

module DiscourseDataExplorer
  module Policy
    class ExecutionSucceeded < Service::PolicyBase
      delegate :query_run, to: :context, private: true
      delegate :error, :succeeded?, to: :query_run, private: true

      def call = succeeded?

      def reason
        if error.is_a?(ValidationError)
          error.message
        elsif guardian.is_admin?
          QueryErrorFormatter.message(error)
        else
          I18n.t("discourse_data_explorer.errors.query_execution_failed")
        end
      end
    end
  end
end
