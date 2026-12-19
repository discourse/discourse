# frozen_string_literal: true

# Spike: a feature's Overview tab (AdminFeatureSummaries).
class Admin::FeatureSummariesController < Admin::StaffController
  def show
    summary = AdminFeatureSummaries.for(params[:feature_id], guardian)
    raise Discourse::NotFound if !summary

    render json: summary.as_json
  end
end
