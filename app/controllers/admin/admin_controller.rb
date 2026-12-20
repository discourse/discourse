# frozen_string_literal: true

class Admin::AdminController < ApplicationController
  requires_login
  before_action :ensure_admin
  include AdminNavigationPreload

  def index
    render body: nil
  end

  private

  def api_key_authenticated?
    is_api? || is_user_api?
  end
end
