# frozen_string_literal: true

class Admin::StaffController < ApplicationController
  requires_login
  before_action :ensure_staff
  include AdminNavigationPreload

  # Serves the admin app for pages moderators can use too.
  def index
    render body: nil
  end
end
