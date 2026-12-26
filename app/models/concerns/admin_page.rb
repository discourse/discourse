# frozen_string_literal: true

# A link to an admin page in the new admin navigation: a relative /admin URL
# with the title and icon it had when it was saved.
module AdminPage
  extend ActiveSupport::Concern

  URL_FORMAT = %r{\A/admin(?:[/?#][^\s]*)?\z}

  included do
    validates :url, presence: true, length: { maximum: 1000 }, format: { with: URL_FORMAT }
    validates :title, presence: true, length: { maximum: 200 }
    validates :icon, length: { maximum: 50 }, format: { with: /\A[a-z0-9-]*\z/ }
  end

  def as_page_json
    { url:, title:, icon:, at: updated_at }
  end
end
