# frozen_string_literal: true

# A link to a page in the admin navigation.
module AdminPage
  extend ActiveSupport::Concern

  URL_FORMAT = %r{\A/admin(?:[/?#][^\s]*)?\z}

  included do
    validates :url, presence: true, length: { maximum: 1000 }, format: { with: URL_FORMAT }
    validates :icon, length: { maximum: 50 }, format: { with: /\A[a-z0-9-]*\z/ }
  end
end
