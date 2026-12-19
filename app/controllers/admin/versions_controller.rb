# frozen_string_literal: true

class Admin::VersionsController < Admin::StaffController
  def show
    render json:
             DiscourseUpdates.check_version.as_json.merge(
               discourse_updated_at: Discourse.last_commit_date,
             )
  end
end
